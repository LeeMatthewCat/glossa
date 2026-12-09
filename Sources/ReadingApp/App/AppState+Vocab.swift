import Foundation
import ReadingCore

public struct QuickPreviewCardItem: Identifiable, Equatable, Sendable {
    public var id: String { lemma }
    public let lemma: String
    public let displayForm: String
    public let ipa: String
    public let primaryPos: String
    public let zhBrief: String
    public let definitions: [DictionaryDefinition]
    public let examples: [DictionaryExample]
    public let inflections: [DictionaryInflection]
    public var stage: VocabStatusStage

    public init(
        lemma: String,
        displayForm: String,
        ipa: String = "",
        primaryPos: String = "",
        zhBrief: String = "",
        definitions: [DictionaryDefinition] = [],
        examples: [DictionaryExample] = [],
        inflections: [DictionaryInflection] = [],
        stage: VocabStatusStage = .cramStaged
    ) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.ipa = ipa
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.definitions = definitions
        self.examples = examples
        self.inflections = inflections
        self.stage = stage
    }
}

public struct QuickPreviewSession: Equatable, Sendable {
    public let tagName: String?
    public var items: [QuickPreviewCardItem]
    public var currentIndex: Int

    public var currentItem: QuickPreviewCardItem? {
        guard items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    public var canGoPrevious: Bool { currentIndex > 0 }
    public var canGoNext: Bool { currentIndex + 1 < items.count }
    public var isLastCard: Bool { !items.isEmpty && currentIndex == items.count - 1 }

    public init(tagName: String?, items: [QuickPreviewCardItem], currentIndex: Int = 0) {
        self.tagName = tagName
        self.items = items
        self.currentIndex = currentIndex
    }
}

extension AppState {
    // MARK: - Vocab Tag Operations (#49)

    @discardableResult
    public func addTag(
        _ tagName: String,
        toLemma lemma: String,
        isProperNoun: Bool = false,
        now: Date = Date()
    ) -> [String] {
        do {
            let updated = try service.addTag(tagName, toLemma: lemma, isProperNoun: isProperNoun, now: now)
            reloadVocabState(now: now)
            return updated
        } catch {
            showToast(error.localizedDescription)
            return (try? service.tags(forLemma: lemma, isProperNoun: isProperNoun)) ?? []
        }
    }

    @discardableResult
    public func removeTag(
        _ tagName: String,
        fromLemma lemma: String,
        isProperNoun: Bool = false,
        now: Date = Date()
    ) -> [String] {
        do {
            let updated = try service.removeTag(tagName, fromLemma: lemma, isProperNoun: isProperNoun, now: now)
            reloadVocabState(now: now)
            return updated
        } catch {
            showToast("移除標籤失敗")
            return (try? service.tags(forLemma: lemma, isProperNoun: isProperNoun)) ?? []
        }
    }

    public func renameTag(from oldName: String, to newName: String, now: Date = Date()) {
        do {
            try service.renameTag(from: oldName, to: newName, now: now)
            reloadVocabState(now: now)
            showToast("已將標籤「\(oldName)」更名為「\(ReadingService.normalizeTagName(newName))」")
        } catch {
            showToast("更名標籤失敗：\(error.localizedDescription)")
        }
    }

    public func deleteTag(named name: String, now: Date = Date()) {
        do {
            try service.deleteTag(named: name)
            reloadVocabState(now: now)
            showToast("已刪除標籤「\(name)」")
        } catch {
            showToast("刪除標籤失敗")
        }
    }

    // MARK: - Batch Import & 4-Way Cram Status Transitions (#50)

    @discardableResult
    public func batchImportCramWords(
        rawText: String,
        tagName: String?,
        now: Date = Date()
    ) -> BatchImportResult? {
        do {
            let result = try service.batchImportCramWords(rawText: rawText, tagName: tagName, now: now)
            reloadVocabState(now: now)
            if result.totalCount > 0 {
                let tagSuffix = result.tagName.map { "（#\($0)）" } ?? ""
                showToast("已批次處理 \(result.totalCount) 詞：新增 \(result.newEntries.count) 詞、補貼標籤 \(result.existingTaggedEntries.count) 詞\(tagSuffix)")
            }
            return result
        } catch {
            showToast("批次加入失敗：\(error.localizedDescription)")
            return nil
        }
    }

    @discardableResult
    public func setVocabStatusStage(
        lemma: String,
        stage: VocabStatusStage,
        displayForm: String? = nil,
        origin: VocabOrigin = .manual,
        now: Date = Date()
    ) -> VocabEntry? {
        do {
            let saved = try service.setVocabStatusStage(
                lemma: lemma,
                stage: stage,
                displayForm: displayForm,
                origin: origin,
                now: now
            )
            reloadVocabState(now: now)
            switch stage {
            case .cramStaged:
                showToast("已退回「考前暫存」")
            case .unknown:
                showToast("已轉正為主動單字「不會」（排於明天複習）")
            case .learning:
                showToast("已轉正為主動單字「不熟」")
            case .mastered:
                showToast("已轉正為主動單字「已掌握」")
            }
            return saved
        } catch {
            showToast("更新詞條狀態失敗")
            return nil
        }
    }

    // MARK: - Quick Preview Flow (#51)

    public func startQuickPreview(from result: BatchImportResult) {
        guard !result.newEntries.isEmpty else {
            quickPreviewSession = nil
            return
        }
        let cards: [QuickPreviewCardItem] = result.newEntries.map { entry in
            let detail = try? service.vocabDetail(lemma: entry.lemma, isProperNoun: false)
            let dict = detail?.dictionaryEntry
            return QuickPreviewCardItem(
                lemma: entry.lemma,
                displayForm: entry.displayForm,
                ipa: dict?.ipa ?? "",
                primaryPos: dict?.primaryPos ?? "",
                zhBrief: dict?.zhBrief ?? "",
                definitions: dict?.definitions ?? [],
                examples: dict?.examples ?? [],
                inflections: dict?.inflections ?? [],
                stage: .cramStaged
            )
        }
        quickPreviewSession = QuickPreviewSession(tagName: result.tagName, items: cards, currentIndex: 0)
    }

    public func setQuickPreviewStage(_ stage: VocabStatusStage, now: Date = Date()) {
        guard var session = quickPreviewSession,
              let item = session.currentItem else { return }
        if setVocabStatusStage(lemma: item.lemma, stage: stage, displayForm: item.displayForm, origin: .manual, now: now) != nil {
            session.items[session.currentIndex].stage = stage
            quickPreviewSession = session
        }
    }

    public func quickPreviewNext() {
        guard var session = quickPreviewSession, session.canGoNext else { return }
        stopSpeaking()
        session.currentIndex += 1
        quickPreviewSession = session
    }

    public func quickPreviewPrevious() {
        guard var session = quickPreviewSession, session.canGoPrevious else { return }
        stopSpeaking()
        session.currentIndex -= 1
        quickPreviewSession = session
    }

    public func finishQuickPreview() {
        stopSpeaking()
        quickPreviewSession = nil
    }

    // MARK: - Reader Lookup Shortcut Operations (#32)

    @discardableResult
    public func applyLookupFamiliarityShortcut(
        _ familiarity: Familiarity,
        for lookup: WordLookupResult,
        articleId: String? = nil,
        focusIndex: Int? = nil,
        now: Date = Date()
    ) -> WordLookupResult? {
        let wasActive = lookup.generalEntry?.entryKind == .active
        let display = lookup.lemma.isEmpty ? lookup.surfaceForm : lookup.lemma
        let origin: VocabOrigin = {
            if let articleId, let focusIndex {
                return .article(articleId: articleId, focusIndex: focusIndex)
            }
            return .manual
        }()
        do {
            _ = try service.setFamiliarity(
                lemma: lookup.lemma,
                familiarity: familiarity,
                displayForm: lookup.surfaceForm,
                origin: origin,
                now: now
            )
            reloadVocabState(now: now)
            if wasActive {
                showToast("已將「\(display)」設為「\(familiarity.displayTitle)」")
            } else {
                showToast("已收錄「\(display)」並設為「\(familiarity.displayTitle)」")
            }
            return try service.lookupWord(surfaceForm: lookup.surfaceForm, preferProperNoun: false)
        } catch {
            showToast("更新熟悉度失敗")
            return nil
        }
    }

    @discardableResult
    public func applyLookupRemoveShortcut(for lookup: WordLookupResult) -> WordLookupResult? {
        let display = lookup.lemma.isEmpty ? lookup.surfaceForm : lookup.lemma
        do {
            if lookup.showingProperNoun, lookup.properNounEntry != nil {
                try service.removeProperNoun(lemma: lookup.lemma)
                reloadVocabState()
                showToast("已移除專有名詞「\(lookup.properNounEntry?.displayForm ?? display)」")
                return try service.lookupWord(surfaceForm: lookup.surfaceForm, preferProperNoun: false)
            } else if lookup.generalEntry != nil {
                try service.removeGeneralEntry(lemma: lookup.lemma)
                reloadVocabState()
                showToast("已從單字庫移除「\(display)」")
                return try service.lookupWord(surfaceForm: lookup.surfaceForm, preferProperNoun: false)
            } else {
                showToast("「\(display)」尚未加入單字庫")
                return lookup
            }
        } catch {
            showToast("移除失敗")
            return nil
        }
    }
}
