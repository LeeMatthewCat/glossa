import SwiftUI
import ReadingCore

/// Unified 4-option sliding control `[ 暫存 | 不會 | 不熟 | 已掌握 ]` shared by Quick Preview, Vocab Detail, and Reader LookupTray (#50, #51).
struct FourWayVocabStatusControl: View {
    let selection: VocabStatusStage
    let palette: ThemePalette
    let height: CGFloat
    let onSelect: (VocabStatusStage) -> Void

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        selection: VocabStatusStage,
        palette: ThemePalette,
        height: CGFloat = 36,
        onSelect: @escaping (VocabStatusStage) -> Void
    ) {
        self.selection = selection
        self.palette = palette
        self.height = height
        self.onSelect = onSelect
    }

    var body: some View {
        SlidingSegmentedControl(
            items: VocabStatusStage.allCases,
            selection: selection,
            palette: palette,
            tone: { stage in
                switch stage {
                case .cramStaged: return .cramStaged
                case .unknown: return .unknown
                case .learning: return .learning
                case .mastered: return .mastered
                }
            },
            onSelect: { stage in
                guard stage != selection else { return }
                onSelect(stage)
            }
        ) { stage, isSelected, ink in
            Text(stage.displayTitle)
                .font(s.font(height <= 32 ? 12 : 13, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .frame(height: s.pt(height - 6))
        }
        .frame(width: s.pt(height <= 32 ? 252 : 284))
    }
}
