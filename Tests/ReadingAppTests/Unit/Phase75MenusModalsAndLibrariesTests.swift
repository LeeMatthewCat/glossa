import AppKit
import Foundation
import SwiftUI
import XCTest
import ReadingCore
@testable import ReadingApp

@MainActor
final class Phase75MenusModalsAndLibrariesTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_300_000)

    private func locateSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir.deleteLastPathComponent()
        }
        throw NSError(
            domain: "Phase75MenusModalsAndLibrariesTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeSampleEntry(
        lemma: String = "reject",
        displayForm: String = "reject",
        isProperNoun: Bool = false,
        entryKind: VocabEntryKind = .active,
        familiarity: Familiarity? = .learning
    ) -> VocabEntry {
        VocabEntry(
            id: "\(lemma)::\(isProperNoun ? "proper" : "general")",
            lemma: lemma,
            displayForm: displayForm,
            isProperNoun: isProperNoun,
            entryKind: entryKind,
            familiarity: familiarity,
            properNote: "",
            extendedSourceLemma: nil,
            createdAt: baseNow,
            updatedAt: baseNow
        )
    }

    private func makeSampleDetail(
        lemma: String = "reject",
        displayForm: String = "reject",
        isProperNoun: Bool = false,
        entry: VocabEntry?
    ) -> VocabDetail {
        VocabDetail(
            lemma: lemma,
            displayForm: displayForm,
            isProperNoun: isProperNoun,
            entry: entry,
            dictionaryEntry: nil,
            sourceSentences: [],
            relatedGroups: RelatedWordGroups()
        )
    }

    private func extractItems(from entries: [GlossaMenuEntry]) -> [GlossaMenuItem] {
        entries.compactMap { entry in
            if case .item(let item) = entry { return item }
            return nil
        }
    }

    private func countDividers(in entries: [GlossaMenuEntry]) -> Int {
        entries.reduce(0) { acc, entry in
            if case .divider = entry { return acc + 1 }
            return acc
        }
    }

    // MARK: - Item 8: Vocab Detail "⋯" Menu Specs

    func testVocabDetailMoreMenuSpecsForActiveProperIgnoredAndUncollectedWords() {
        var toggledProper = 0
        var toggledIgnored = 0
        var removed = 0

        // 1. General active word
        let activeDetail = makeSampleDetail(
            entry: makeSampleEntry(entryKind: .active, familiarity: .unknown)
        )
        let activeEntries = VocabLibraryView.detailMoreMenuEntries(
            detail: activeDetail,
            onToggleProperNoun: { toggledProper += 1 },
            onToggleIgnored: { toggledIgnored += 1 },
            onRemoveFromVocab: { removed += 1 }
        )
        let activeItems = extractItems(from: activeEntries)
        XCTAssertEqual(activeItems.count, 3)
        XCTAssertEqual(countDividers(in: activeEntries), 1)

        XCTAssertEqual(activeItems[0].title, "標為專有名詞")
        XCTAssertEqual(activeItems[0].systemImage, "tag")
        XCTAssertEqual(activeItems[0].iconColor, .properBlue)
        XCTAssertFalse(activeItems[0].isDestructive)

        XCTAssertEqual(activeItems[1].title, "標為已忽略")
        XCTAssertEqual(activeItems[1].systemImage, "eye.slash")
        XCTAssertEqual(activeItems[1].iconColor, .secondary)
        XCTAssertFalse(activeItems[1].isDestructive)

        XCTAssertEqual(activeItems[2].title, "移出單字庫")
        XCTAssertEqual(activeItems[2].systemImage, "trash")
        XCTAssertEqual(activeItems[2].iconColor, .destructive)
        XCTAssertTrue(activeItems[2].isDestructive)

        activeItems[0].action()
        activeItems[1].action()
        activeItems[2].action()
        XCTAssertEqual(toggledProper, 1)
        XCTAssertEqual(toggledIgnored, 1)
        XCTAssertEqual(removed, 1)

        // 2. Proper noun: outlined `tag.slash` (not filled) and no remove-from-vocab row
        let properDetail = makeSampleDetail(
            lemma: "apple",
            displayForm: "Apple",
            isProperNoun: true,
            entry: makeSampleEntry(
                lemma: "apple",
                displayForm: "Apple",
                isProperNoun: true,
                entryKind: .properNoun,
                familiarity: nil
            )
        )
        let properEntries = VocabLibraryView.detailMoreMenuEntries(
            detail: properDetail,
            onToggleProperNoun: {},
            onToggleIgnored: {},
            onRemoveFromVocab: {}
        )
        let properItems = extractItems(from: properEntries)
        XCTAssertEqual(properItems.count, 2)
        XCTAssertEqual(countDividers(in: properEntries), 0)
        XCTAssertEqual(properItems[0].title, "取消專有名詞")
        XCTAssertEqual(properItems[0].systemImage, "tag.slash")
        XCTAssertEqual(properItems[0].iconColor, .properBlue)

        // 3. Ignored word: `eye` icon stays neutral `.secondary`
        let ignoredDetail = makeSampleDetail(
            entry: makeSampleEntry(entryKind: .ignored, familiarity: nil)
        )
        let ignoredEntries = VocabLibraryView.detailMoreMenuEntries(
            detail: ignoredDetail,
            onToggleProperNoun: {},
            onToggleIgnored: {},
            onRemoveFromVocab: {}
        )
        let ignoredItems = extractItems(from: ignoredEntries)
        XCTAssertEqual(ignoredItems.count, 3)
        XCTAssertEqual(ignoredItems[1].title, "取消已忽略")
        XCTAssertEqual(ignoredItems[1].systemImage, "eye")
        XCTAssertEqual(ignoredItems[1].iconColor, .secondary)

        // 4. Uncollected candidate: omits remove-from-vocab row
        let uncollectedDetail = makeSampleDetail(entry: nil)
        let uncollectedEntries = VocabLibraryView.detailMoreMenuEntries(
            detail: uncollectedDetail,
            onToggleProperNoun: {},
            onToggleIgnored: {},
            onRemoveFromVocab: {}
        )
        XCTAssertEqual(extractItems(from: uncollectedEntries).count, 2)
        XCTAssertEqual(countDividers(in: uncollectedEntries), 0)
    }

    func testVocabDetailAndLookupTrayMoreMenusMatchAcrossAllEntryStates() {
        struct MenuSignature: Equatable {
            let id: String
            let title: String
            let systemImage: String?
            let iconColor: GlossaMenuIconColor
            let isDestructive: Bool
        }
        func signature(of entries: [GlossaMenuEntry]) -> [MenuSignature] {
            entries.map { entry in
                switch entry {
                case .divider(let id):
                    return MenuSignature(id: "div:\(id)", title: "-", systemImage: nil, iconColor: .secondary, isDestructive: false)
                case .item(let item):
                    return MenuSignature(
                        id: item.id,
                        title: item.title,
                        systemImage: item.systemImage,
                        iconColor: item.iconColor,
                        isDestructive: item.isDestructive
                    )
                }
            }
        }

        func makeLookupResult(
            lemma: String = "adapt",
            surfaceForm: String = "adapt",
            generalEntry: VocabEntry? = nil,
            properNounEntry: VocabEntry? = nil,
            showingProperNoun: Bool = false
        ) -> WordLookupResult {
            WordLookupResult(
                surfaceForm: surfaceForm,
                lemma: lemma,
                inflectionLabel: nil,
                dictionaryEntry: nil,
                generalEntry: generalEntry,
                properNounEntry: properNounEntry,
                isIgnored: generalEntry?.entryKind == .ignored,
                extendedSourceLemma: nil,
                counterpartInfo: nil,
                showingProperNoun: showingProperNoun
            )
        }

        let activeEntry = makeSampleEntry(entryKind: .active, familiarity: .learning)
        let properEntry = makeSampleEntry(
            lemma: "apple",
            displayForm: "Apple",
            isProperNoun: true,
            entryKind: .properNoun,
            familiarity: nil
        )
        let ignoredEntry = makeSampleEntry(entryKind: .ignored, familiarity: nil)

        // 1. General active word
        XCTAssertEqual(
            signature(of: VocabLibraryView.detailMoreMenuEntries(
                detail: makeSampleDetail(entry: activeEntry),
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            signature(of: LookupTrayView.moreMenuEntries(
                result: makeLookupResult(generalEntry: activeEntry),
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            "Active entry menus must match between Vocab Detail and Lookup Tray"
        )

        // 2. Proper noun
        XCTAssertEqual(
            signature(of: VocabLibraryView.detailMoreMenuEntries(
                detail: makeSampleDetail(lemma: "apple", displayForm: "Apple", isProperNoun: true, entry: properEntry),
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            signature(of: LookupTrayView.moreMenuEntries(
                result: makeLookupResult(lemma: "apple", surfaceForm: "Apple", properNounEntry: properEntry, showingProperNoun: true),
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            "Proper noun menus must match between Vocab Detail and Lookup Tray"
        )

        // 3. Ignored word (critical #193 parity check)
        let detailIgnored = VocabLibraryView.detailMoreMenuEntries(
            detail: makeSampleDetail(entry: ignoredEntry),
            onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
        )
        let lookupIgnored = LookupTrayView.moreMenuEntries(
            result: makeLookupResult(generalEntry: ignoredEntry),
            onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
        )
        XCTAssertEqual(signature(of: detailIgnored), signature(of: lookupIgnored))
        XCTAssertEqual(extractItems(from: lookupIgnored).map(\.title), ["標為專有名詞", "取消已忽略", "移出單字庫"])

        // 4. Uncollected word
        XCTAssertEqual(
            signature(of: VocabLibraryView.detailMoreMenuEntries(
                detail: makeSampleDetail(entry: nil),
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            signature(of: LookupTrayView.moreMenuEntries(
                result: makeLookupResult(generalEntry: nil, properNounEntry: nil),
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            "Uncollected word menus must match between Vocab Detail and Lookup Tray"
        )

        // 5. Dual entry (general + linked proper noun) viewed on general side
        let dualGeneralDetail = VocabDetail(
            lemma: "apple",
            displayForm: "apple",
            isProperNoun: false,
            entry: makeSampleEntry(lemma: "apple", displayForm: "apple", entryKind: .active, familiarity: .unknown),
            linkedProperNoun: properEntry,
            dictionaryEntry: nil,
            sourceSentences: [],
            relatedGroups: RelatedWordGroups()
        )
        let dualGeneralLookup = makeLookupResult(
            lemma: "apple",
            surfaceForm: "apple",
            generalEntry: dualGeneralDetail.entry,
            properNounEntry: properEntry,
            showingProperNoun: false
        )
        XCTAssertEqual(
            signature(of: VocabLibraryView.detailMoreMenuEntries(
                detail: dualGeneralDetail,
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            signature(of: LookupTrayView.moreMenuEntries(
                result: dualGeneralLookup,
                onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
            )),
            "Dual-entry general view menus must match between Vocab Detail and Lookup Tray"
        )

        // 6. Dual entry (proper noun + ignored general entry) viewed on proper noun side (#196)
        let ignoredAppleEntry = makeSampleEntry(
            lemma: "apple",
            displayForm: "apple",
            isProperNoun: false,
            entryKind: .ignored,
            familiarity: nil
        )
        let dualProperIgnoredDetail = VocabDetail(
            lemma: "apple",
            displayForm: "Apple",
            isProperNoun: true,
            entry: properEntry,
            linkedProperNoun: nil,
            dictionaryEntry: nil,
            sourceSentences: [],
            relatedGroups: RelatedWordGroups()
        )
        let dualProperIgnoredLookup = makeLookupResult(
            lemma: "apple",
            surfaceForm: "Apple",
            generalEntry: ignoredAppleEntry,
            properNounEntry: properEntry,
            showingProperNoun: true
        )
        let detailDualProperIgnored = VocabLibraryView.detailMoreMenuEntries(
            detail: dualProperIgnoredDetail,
            onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
        )
        let lookupDualProperIgnored = LookupTrayView.moreMenuEntries(
            result: dualProperIgnoredLookup,
            onToggleProperNoun: {}, onToggleIgnored: {}, onRemoveFromVocab: {}
        )
        XCTAssertEqual(
            signature(of: detailDualProperIgnored),
            signature(of: lookupDualProperIgnored),
            "Proper noun view with an ignored general entry must match between Vocab Detail and Lookup Tray"
        )
        let dualProperItems = extractItems(from: lookupDualProperIgnored)
        XCTAssertEqual(dualProperItems.count, 2)
        XCTAssertEqual(countDividers(in: lookupDualProperIgnored), 0)
        XCTAssertEqual(dualProperItems[0].title, "取消專有名詞")
        XCTAssertEqual(dualProperItems[0].systemImage, "tag.slash")
        XCTAssertEqual(dualProperItems[0].iconColor, .properBlue)
        XCTAssertEqual(dualProperItems[1].title, "標為已忽略")
        XCTAssertEqual(dualProperItems[1].systemImage, "eye.slash")
        XCTAssertEqual(dualProperItems[1].iconColor, .secondary)
    }

    // MARK: - Item 8: Vocab Tag "⋯" Menu Specs

    func testVocabTagMoreMenuEntriesAndActions() {
        var renamed = false
        var deleted = false

        let entries = VocabLibraryView.tagMenuEntries(
            onRename: { renamed = true },
            onDelete: { deleted = true }
        )
        let items = extractItems(from: entries)

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(countDividers(in: entries), 1)

        XCTAssertEqual(items[0].title, "重新命名")
        XCTAssertEqual(items[0].systemImage, "pencil")
        XCTAssertEqual(items[0].iconColor, .secondary)
        XCTAssertFalse(items[0].isDestructive)

        XCTAssertEqual(items[1].title, "刪除標籤")
        XCTAssertEqual(items[1].systemImage, "trash")
        XCTAssertEqual(items[1].iconColor, .destructive)
        XCTAssertTrue(items[1].isDestructive)

        items[0].action()
        items[1].action()
        XCTAssertTrue(renamed)
        XCTAssertTrue(deleted)
    }

    // MARK: - Item 8: Morpheme Sort Menu Specs

    func testMorphemeSortMenuEntriesReflectSelectionAndTriggerCallback() {
        var chosen: WordRootLibrarySort?
        let entries = MorphemeRootAtlasView.sortMenuEntries(
            currentSort: .totalWordCount,
            onSelect: { chosen = $0 }
        )
        let items = extractItems(from: entries)

        XCTAssertEqual(items.count, WordRootLibrarySort.allCases.count)
        XCTAssertEqual(countDividers(in: entries), 0)
        XCTAssertTrue(items.allSatisfy { $0.systemImage == nil })

        let selectedItems = items.filter(\.isSelected)
        XCTAssertEqual(selectedItems.count, 1)
        XCTAssertEqual(selectedItems.first?.id, WordRootLibrarySort.totalWordCount.rawValue)
        XCTAssertEqual(selectedItems.first?.title, MorphemeRootAtlasView.sortDisplayTitle(.totalWordCount))

        if let alphaItem = items.first(where: { $0.id == WordRootLibrarySort.alphabetical.rawValue }) {
            alphaItem.action()
        } else {
            XCTFail("Expected alphabetical sort entry")
        }
        XCTAssertEqual(chosen, .alphabetical)
    }

    // MARK: - Item 9: Morpheme Quiz Disabled Button (Option A)

    func testQuizHomePrimaryButtonDisabledOptionARendersAcrossAllThreeThemes() {
        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)

            let disabledBtn = QuizHomePrimaryButton(
                title: "開始到期複習（0）",
                isDisabled: true,
                palette: palette,
                action: {}
            )
            let disabledHost = NSHostingView(rootView: disabledBtn)
            XCTAssertGreaterThan(disabledHost.fittingSize.width, 100, "\(theme.rawValue): disabled button width")
            XCTAssertGreaterThan(disabledHost.fittingSize.height, 24, "\(theme.rawValue): disabled button height")

            let enabledBtn = QuizHomePrimaryButton(
                title: "開始到期複習（5）",
                isDisabled: false,
                palette: palette,
                action: {}
            )
            let enabledHost = NSHostingView(rootView: enabledBtn)
            XCTAssertGreaterThan(enabledHost.fittingSize.width, 100, "\(theme.rawValue): enabled button width")
            XCTAssertGreaterThan(enabledHost.fittingSize.height, 24, "\(theme.rawValue): enabled button height")
        }
    }

    // MARK: - Item 10: Article Delete & Vocab Tag Rename Custom Modal Specs

    func testArticleDeleteAndVocabTagRenameModalSpecsAndRendering() {
        let article = Article(
            id: "art-1",
            title: "The Economics of Attention",
            rawBody: "Attention is scarce.",
            paragraphs: [["Attention is scarce."]],
            sentenceCount: 1,
            farthestFocusIndex: 0,
            lastFocusIndex: 0,
            createdAt: baseNow,
            updatedAt: baseNow
        )

        let deleteSpec = ArticleLibraryView.deleteConfirmationSpec(for: article)
        XCTAssertEqual(deleteSpec.title, "確定要刪除這篇文章嗎？")
        XCTAssertTrue(deleteSpec.message.contains("The Economics of Attention"))
        XCTAssertEqual(deleteSpec.confirmTitle, "刪除文章")
        XCTAssertEqual(deleteSpec.role, .destructive)
        XCTAssertFalse(deleteSpec.isTextInputMode)
        XCTAssertTrue(deleteSpec.canSubmit(text: ""))

        let renameSpec = VocabLibraryView.renameTagModalSpec(oldName: "期中考")
        XCTAssertEqual(renameSpec.title, "重新命名標籤")
        XCTAssertTrue(renameSpec.message.contains("#期中考"))
        XCTAssertEqual(renameSpec.confirmTitle, "儲存")
        XCTAssertEqual(renameSpec.role, .primary)
        XCTAssertEqual(renameSpec.textFieldPlaceholder, "新標籤名稱")
        XCTAssertTrue(renameSpec.isTextInputMode)
        XCTAssertFalse(renameSpec.canSubmit(text: "   "))
        XCTAssertTrue(renameSpec.canSubmit(text: "期末考"))

        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)

            let deleteCard = NSHostingView(
                rootView: GlossaConfirmModalCard(
                    spec: deleteSpec,
                    palette: palette,
                    inputText: .constant(""),
                    onCancel: {},
                    onConfirm: {}
                )
            )
            XCTAssertGreaterThan(deleteCard.fittingSize.width, 400)
            XCTAssertGreaterThan(deleteCard.fittingSize.height, 120)

            let renameCard = NSHostingView(
                rootView: GlossaConfirmModalCard(
                    spec: renameSpec,
                    palette: palette,
                    inputText: .constant("期末考"),
                    onCancel: {},
                    onConfirm: {}
                )
            )
            XCTAssertGreaterThan(renameCard.fittingSize.width, 400)
            XCTAssertGreaterThan(renameCard.fittingSize.height, 150)
        }
    }

    // MARK: - Item 11: Sliding Segment Tones & Morpheme Root Atlas Sort/Filter State

    func testVocabAndMorphemeSlidingSegmentTones() {
        XCTAssertEqual(VocabLibraryView.primaryCategorySegmentTone(for: .all), .neutralPrimary)
        XCTAssertEqual(VocabLibraryView.primaryCategorySegmentTone(for: .unknown), .unknown)
        XCTAssertEqual(VocabLibraryView.primaryCategorySegmentTone(for: .learning), .learning)
        XCTAssertEqual(VocabLibraryView.primaryCategorySegmentTone(for: .mastered), .mastered)

        XCTAssertEqual(MorphemeFamiliaritySegmentedControl.tone(for: .unknown), .unknown)
        XCTAssertEqual(MorphemeFamiliaritySegmentedControl.tone(for: .learning), .learning)
        XCTAssertEqual(MorphemeFamiliaritySegmentedControl.tone(for: .mastered), .mastered)

        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)
            let unmarked = NSHostingView(
                rootView: MorphemeFamiliaritySegmentedControl(selected: nil, palette: palette) { _ in }
            )
            XCTAssertGreaterThan(unmarked.fittingSize.width, 180)
            XCTAssertGreaterThan(unmarked.fittingSize.height, 24)

            let unknown = NSHostingView(
                rootView: MorphemeFamiliaritySegmentedControl(selected: .unknown, palette: palette) { _ in }
            )
            XCTAssertGreaterThan(unknown.fittingSize.width, 180)
            XCTAssertGreaterThan(unknown.fittingSize.height, 24)
        }
    }

    func testMorphemeRootAtlasSortAndFilterUpdatesWithoutRegression() throws {
        let refPath = try locateSampleReferenceDBPath()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        let appState = AppState(service: service)
        appState.reloadAll(now: baseNow)

        XCTAssertEqual(appState.rootLibraryFilter, .all)
        XCTAssertEqual(appState.rootLibrarySort, .highFrequency)
        XCTAssertEqual(Set(MorphemeRootAtlasView.statusFilterOrder), Set(WordRootLibraryFilter.allCases))

        appState.setRootLibrarySort(.alphabetical)
        XCTAssertEqual(appState.rootLibrarySort, .alphabetical)

        appState.setRootLibrarySort(.totalWordCount)
        XCTAssertEqual(appState.rootLibrarySort, .totalWordCount)

        appState.setRootLibraryFilter(.notStarted)
        XCTAssertEqual(appState.rootLibraryFilter, .notStarted)

        appState.setRootLibraryFilter(.all)
        XCTAssertEqual(appState.rootLibraryFilter, .all)

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            let atlasHost = NSHostingView(
                rootView: MorphemeRootAtlasView(appState: appState)
                    .frame(width: 960, height: 640)
            )
            XCTAssertGreaterThan(atlasHost.fittingSize.width, 0)
        }
    }
}
