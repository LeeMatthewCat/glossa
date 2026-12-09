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
        VStack(alignment: .leading, spacing: 6) {
            WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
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
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: compact ? 9.5 : 10, weight: .semibold))
                            Text(tags.isEmpty ? "加上標籤" : "標籤")
                                .font(.system(size: compact ? 11.5 : 12, weight: .medium))
                        }
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, compact ? 8 : 9)
                        .padding(.vertical, compact ? 3 : 4)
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
                    HStack(spacing: 5) {
                        Text("既有標籤")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.inkMuted)

                        ForEach(filteredSuggestions.prefix(8)) { suggestion in
                            Button {
                                commitTag(suggestion.name)
                            } label: {
                                HStack(spacing: 3) {
                                    Text("#\(suggestion.name)")
                                        .font(.system(size: 11.5, weight: .medium))
                                    Text("\(suggestion.entryCount)")
                                        .font(.system(size: 10.5))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.inkMuted)
                                }
                                .foregroundStyle(palette.inkSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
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
        HStack(spacing: 4) {
            Text("#")
                .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)
            Text(tag)
                .font(.system(size: compact ? 11.5 : 12, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)

            Button {
                onRemoveTag(tag)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(palette.inkMuted)
                    .padding(2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("移除標籤「\(tag)」")
        }
        .padding(.leading, compact ? 8 : 9)
        .padding(.trailing, compact ? 5 : 6)
        .padding(.vertical, compact ? 3 : 4)
        .background(palette.bgSurfaceSoft, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.borderStrong, lineWidth: 1)
        )
    }

    private var inlineInputPill: some View {
        let cleanedDraft = ReadingService.normalizeTagName(draftTag)
        return HStack(spacing: 4) {
            Text("#")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.inkMuted)

            TextField("輸入標籤…", text: $draftTag)
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 11.5 : 12))
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 92)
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
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(cleanedDraft.isEmpty ? palette.inkMuted : palette.accent)
                    .padding(2)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, compact ? 2.5 : 3.5)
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
