import SwiftUI
import ReadingCore

/// Neutral warm-paper tag capsule row with inline input and existing-tag suggestions (#49).
/// Used in both Vocab Detail and Reader LookupTray (intentionally omitted from left vocab list rows).
struct VocabTagEditorView: View {
    let tags: [String]
    let allTags: [VocabTagSummary]
    let palette: ThemePalette
    let compact: Bool
    let onAddTag: (String) -> Void
    let onRemoveTag: (String) -> Void

    @State private var isAdding: Bool = false
    @State private var draftTag: String = ""
    @FocusState private var isInputFocused: Bool
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        tags: [String],
        allTags: [VocabTagSummary],
        palette: ThemePalette,
        compact: Bool = false,
        onAddTag: @escaping (String) -> Void,
        onRemoveTag: @escaping (String) -> Void
    ) {
        self.tags = tags
        self.allTags = allTags
        self.palette = palette
        self.compact = compact
        self.onAddTag = onAddTag
        self.onRemoveTag = onRemoveTag
    }

    private var filteredSuggestions: [VocabTagSummary] {
        let existingLower = Set(tags.map { $0.lowercased() })
        let query = ReadingService.normalizeTagName(draftTag).lowercased()
        return allTags.filter { summary in
            guard !existingLower.contains(summary.name.lowercased()) else { return false }
            if query.isEmpty { return true }
            return summary.name.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            WrappingFlowLayout(horizontalSpacing: s.pt(6), verticalSpacing: s.pt(6)) {
                ForEach(tags, id: \.self) { tag in
                    tagCapsule(tag)
                }

                if isAdding {
                    inlineInputPill
                } else {
                    Button {
                        isAdding = true
                        isInputFocused = true
                    } label: {
                        HStack(spacing: s.pt(3)) {
                            Image(systemName: "plus")
                                .font(s.icon(compact ? 9.5 : 10, weight: .semibold))
                            Text(tags.isEmpty ? "加上標籤" : "標籤")
                                .font(s.font(compact ? 11.5 : 12, weight: .medium))
                        }
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, s.pt(compact ? 8 : 9))
                        .padding(.vertical, s.pt(compact ? 3 : 4))
                        .background(palette.bgSurfaceSoft.opacity(0.75), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(palette.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("為此詞條貼上詞條標籤")
                }
            }

            if isAdding && !filteredSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: s.pt(5)) {
                        Text("既有標籤")
                            .font(s.font(11, weight: .medium))
                            .foregroundStyle(palette.inkMuted)

                        ForEach(filteredSuggestions.prefix(8)) { suggestion in
                            Button {
                                commitTag(suggestion.name)
                            } label: {
                                HStack(spacing: s.pt(3)) {
                                    Text("#\(suggestion.name)")
                                        .font(s.font(11.5, weight: .medium))
                                    Text("\(suggestion.entryCount)")
                                        .font(s.font(10.5))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.inkMuted)
                                }
                                .foregroundStyle(palette.inkSecondary)
                                .padding(.horizontal, s.pt(8))
                                .padding(.vertical, s.pt(3))
                                .background(palette.bgSurface, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(palette.borderHairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private func tagCapsule(_ tag: String) -> some View {
        HStack(spacing: s.pt(4)) {
            Text("#")
                .font(s.font(compact ? 11 : 11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
            Text(tag)
                .font(s.font(compact ? 11.5 : 12, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
                .glossaTextSelection(hitSlop: EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 2))

            Button {
                onRemoveTag(tag)
            } label: {
                Image(systemName: "xmark")
                    .font(s.icon(8.5, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .padding(s.pt(2))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("移除標籤「\(tag)」")
        }
        .padding(.leading, s.pt(compact ? 8 : 9))
        .padding(.trailing, s.pt(compact ? 5 : 6))
        .padding(.vertical, s.pt(compact ? 3 : 4))
        .background(palette.bgSurfaceSoft, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.borderStrong, lineWidth: 1)
        )
    }

    private var inlineInputPill: some View {
        let cleanedDraft = ReadingService.normalizeTagName(draftTag)
        return HStack(spacing: s.pt(4)) {
            Text("#")
                .font(s.font(11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)

            TextField("輸入標籤…", text: $draftTag)
                .textFieldStyle(.plain)
                .font(s.font(compact ? 11.5 : 12))
                .foregroundStyle(palette.inkPrimary)
                .frame(width: s.pt(92))
                .focused($isInputFocused)
                .onSubmit {
                    commitTag(draftTag)
                }

            Button {
                if !cleanedDraft.isEmpty {
                    commitTag(cleanedDraft)
                } else {
                    cancelAdding()
                }
            } label: {
                Image(systemName: cleanedDraft.isEmpty ? "xmark" : "checkmark")
                    .font(s.icon(9.5, weight: .bold))
                    .foregroundStyle(cleanedDraft.isEmpty ? palette.inkMuted : palette.accent)
                    .padding(s.pt(2))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, s.pt(8))
        .padding(.vertical, s.pt(compact ? 2.5 : 3.5))
        .background(palette.bgSurface, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.accent.opacity(0.65), lineWidth: 1)
        )
        .onExitCommand {
            cancelAdding()
        }
    }

    private func commitTag(_ raw: String) {
        let cleaned = ReadingService.normalizeTagName(raw)
        guard !cleaned.isEmpty else {
            cancelAdding()
            return
        }
        onAddTag(cleaned)
        draftTag = ""
        isAdding = false
        isInputFocused = false
    }

    private func cancelAdding() {
        draftTag = ""
        isAdding = false
        isInputFocused = false
    }
}
