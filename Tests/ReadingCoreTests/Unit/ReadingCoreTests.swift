import Foundation
import XCTest
@testable import ReadingCore

final class ReadingCoreTests: XCTestCase {

    // MARK: - 1. Articles & Focus Units (#1, #3)

    func testArticleSplittingHandlesAbbreviationsDecimalsAndParagraphs() {
        let body = """
        Dr. Smith visited the U.S. economy in 2026. He met Mrs. Chen, e.g. at 3.14 p.m. near Mr. Lee's lab!

        Did models improve, i.e. by 15.0 percent? Yes, they did.
        """

        let paragraphs = ArticleSplitter.splitArticle(rawBody: body)
        XCTAssertEqual(paragraphs.count, 2)
        XCTAssertEqual(paragraphs[0], [
            "Dr. Smith visited the U.S. economy in 2026.",
            "He met Mrs. Chen, e.g. at 3.14 p.m. near Mr. Lee's lab!"
        ])
        XCTAssertEqual(paragraphs[1], [
            "Did models improve, i.e. by 15.0 percent?",
            "Yes, they did."
        ])
        XCTAssertEqual(ArticleSplitter.countSentences(rawBody: body), 4)
    }

    func testArticleImportBlankTitleFocusUnitsProgressAndDeletionCascade() async throws {
        let translator = MockTranslator()
        let service = try TestFixtureBuilder.makeInMemoryService(translator: translator)

        let body = """
        Transformers reshaped modern language models. They adapt rapidly across tasks.

        Readers learn naturally in context.
        """
        let imported = try service.importArticle(title: "   ", rawBody: body)

        // Blank title auto-extracted from first sentence.
        XCTAssertEqual(imported.title, "Transformers reshaped modern language models.")
        XCTAssertEqual(imported.sentenceCount, 3)
        XCTAssertEqual(imported.totalFocusUnits, 4) // 0 = title, 1..3 = body sentences
        XCTAssertEqual(imported.progressPercent, 0)
        XCTAssertFalse(imported.previewText.isEmpty)

        // Verify focus unit 0 is Title and indices 1..3 map to paragraphs.
        let units = imported.focusUnits
        XCTAssertEqual(units.count, 4)
        XCTAssertTrue(units[0].isTitle)
        XCTAssertEqual(units[0].index, 0)
        XCTAssertNil(units[0].paragraphIndex)
        XCTAssertEqual(units[1].paragraphIndex, 0)
        XCTAssertEqual(units[2].paragraphIndex, 0)
        XCTAssertEqual(units[3].paragraphIndex, 1)

        // Progress moves forward monotonically and never decreases when scrolling back.
        let step1 = try service.updateFocus(articleId: imported.id, focusIndex: 2)
        XCTAssertEqual(step1.lastFocusIndex, 2)
        XCTAssertEqual(step1.farthestFocusIndex, 2)
        XCTAssertEqual(step1.progressPercent, 67) // round(2 / 3 * 100)

        let stepBack = try service.updateFocus(articleId: imported.id, focusIndex: 1)
        XCTAssertEqual(stepBack.lastFocusIndex, 1)
        XCTAssertEqual(stepBack.farthestFocusIndex, 2) // monotonic!
        XCTAssertEqual(stepBack.progressPercent, 67)

        let stepEnd = try service.updateFocus(articleId: imported.id, focusIndex: 3)
        XCTAssertEqual(stepEnd.progressPercent, 100)

        // Persist a translation and confirm deletion cascades.
        _ = try await service.translateFocusUnit(articleId: imported.id, focusIndex: 0)
        XCTAssertNotNil(try service.cachedTranslation(articleId: imported.id, focusIndex: 0))

        try service.deleteArticle(id: imported.id)
        XCTAssertNil(try service.getArticle(id: imported.id))
        XCTAssertNil(try service.cachedTranslation(articleId: imported.id, focusIndex: 0))
    }

    // MARK: - 2. Translation Cache & Speech Adapter (#4)

    func testSentenceTranslationCacheHitMissAndSpeechAdapter() async throws {
        let translator = MockTranslator { "翻譯(\($0))" }
        let speaker = MockSpeaker()
        let service = try TestFixtureBuilder.makeInMemoryService(translator: translator, speaker: speaker)

        let article = try service.importArticle(
            title: "Language Learning",
            rawBody: "They went far. AI reshaped reading."
        )

        // Cache miss on title (focusIndex 0)
        let firstTitle = try await service.translateFocusUnit(articleId: article.id, focusIndex: 0)
        XCTAssertEqual(firstTitle.translatedZh, "翻譯(Language Learning)")
        XCTAssertEqual(translator.callCount, 1)

        // Cache hit on title -> translator must NOT be called again
        let secondTitle = try await service.translateFocusUnit(articleId: article.id, focusIndex: 0)
        XCTAssertEqual(secondTitle.translatedZh, firstTitle.translatedZh)
        XCTAssertEqual(translator.callCount, 1)

        // Cache miss on body sentence 1
        let body1 = try await service.translateFocusUnit(articleId: article.id, focusIndex: 1)
        XCTAssertEqual(body1.translatedZh, "翻譯(They went far.)")
        XCTAssertEqual(translator.callCount, 2)

        let allCached = try service.cachedTranslations(articleId: article.id)
        XCTAssertEqual(allCached.count, 2)
        XCTAssertEqual(allCached[0]?.translatedZh, "翻譯(Language Learning)")
        XCTAssertEqual(allCached[1]?.translatedZh, "翻譯(They went far.)")

        // Speech adapter delegation
        XCTAssertFalse(service.isSpeaking)
        service.speak("They went far.")
        XCTAssertTrue(service.isSpeaking)
        XCTAssertEqual(speaker.spokenTexts, ["They went far."])

        service.stopSpeaking()
        XCTAssertFalse(service.isSpeaking)
        XCTAssertEqual(speaker.stopCount, 1)
    }

    // MARK: - 3. Tokenization, Inflection Reverse Lookup & 5-Step Sliding Window (#5)

    func testTokenizationAndInflectionReverseLookup() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        let sentence = "Dr. Chen's models went far, and AI reshaped reading!"
        let tokens = service.tokenize(sentence)
        XCTAssertEqual(tokens.map(\.text).joined(), sentence)
        XCTAssertTrue(tokens.contains(where: { $0.isWord && $0.text == "went" }))
        XCTAssertTrue(tokens.contains(where: { $0.isWord && $0.text == "reshaped" }))

        let wentLookup = try service.lookupWord(surfaceForm: "went")
        XCTAssertEqual(wentLookup.lemma, "go")
        XCTAssertEqual(wentLookup.inflectionLabel, "過去式")
        XCTAssertEqual(wentLookup.dictionaryEntry?.zhBrief, "去；進行")

        let reshapedLookup = try service.lookupWord(surfaceForm: "Reshaped")
        XCTAssertEqual(reshapedLookup.lemma, "reshape")
        XCTAssertEqual(reshapedLookup.inflectionLabel, "過去式")
        XCTAssertEqual(reshapedLookup.dictionaryEntry?.zhBrief, "重塑；改造")

        let possessiveLookup = try service.lookupWord(surfaceForm: "model's")
        XCTAssertEqual(possessiveLookup.lemma, "model")
    }

    func testSystemLemmatizationFallbackResolvesUnlistedInflections() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // None of these forms are in the fixture's `inflections` table.
        let tailored = try service.lookupWord(surfaceForm: "tailored")
        XCTAssertEqual(tailored.lemma, "tailor")
        XCTAssertNotNil(tailored.inflectionLabel)
        XCTAssertEqual(tailored.dictionaryEntry?.zhBrief, "量身打造")

        let accommodating = try service.lookupWord(surfaceForm: "accommodating")
        XCTAssertEqual(accommodating.lemma, "accommodate")
        XCTAssertEqual(accommodating.dictionaryEntry?.zhBrief, "容納；遷就")

        let modifies = try service.lookupWord(surfaceForm: "modifies")
        XCTAssertEqual(modifies.lemma, "modify")
        XCTAssertEqual(modifies.dictionaryEntry?.zhBrief, "修改；微調")

        // Unknown word stays untouched
        let unknown = try service.lookupWord(surfaceForm: "zqxjkw")
        XCTAssertEqual(unknown.lemma, "zqxjkw")
        XCTAssertNil(unknown.dictionaryEntry)
        XCTAssertNil(unknown.inflectionLabel)
    }

    func testHyphenatedCompoundDecompositionAndVocabCollection() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        let compound = try service.lookupWord(surfaceForm: "language-adaptive")
        XCTAssertNil(compound.dictionaryEntry)
        XCTAssertEqual(compound.lemma, "language-adaptive")
        XCTAssertEqual(compound.compoundComponents.count, 2)
        XCTAssertEqual(compound.compoundComponents[0].surfacePart, "language")
        XCTAssertEqual(compound.compoundComponents[0].lemma, "language")
        XCTAssertEqual(compound.compoundComponents[0].zhBrief, "語言")
        XCTAssertEqual(compound.compoundComponents[1].surfacePart, "adaptive")
        XCTAssertEqual(compound.compoundComponents[1].lemma, "adaptive")
        XCTAssertEqual(compound.compoundComponents[1].zhBrief, "適應性的")

        // Component with unlisted inflection also resolves via lemmatizer
        let inflectedCompound = try service.lookupWord(surfaceForm: "model-tailored")
        XCTAssertEqual(inflectedCompound.compoundComponents.count, 2)
        XCTAssertEqual(inflectedCompound.compoundComponents[1].lemma, "tailor")
        XCTAssertEqual(inflectedCompound.compoundComponents[1].zhBrief, "量身打造")

        // Still collectable as an active word
        try service.collectActiveWord(lemma: compound.lemma, displayForm: compound.surfaceForm)
        let afterCollect = try service.lookupWord(surfaceForm: "language-adaptive")
        XCTAssertEqual(afterCollect.generalEntry?.entryKind, .active)
    }

    func testOfflineSystemFallbackCachingAndGracefulMiss() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReadingCoreFallbackTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let userDBPath = tmpDir.appendingPathComponent("user.sqlite").path

        let sysDict = MockSystemDictionary(entries: [
            "serendipity": "意外發現珍奇事物的運氣；機緣巧合"
        ])
        let translator = MockTranslator { term in
            switch term.lowercased() {
            case "quiddity", "the inherent nature or essence of someone or something": return "本質；實質"
            case "ephemerality": return "短暫性"
            default: return ""
            }
        }
        let refDict = try TestFixtureBuilder.makeSampleReferenceDictionary()
        let service = ReadingService(
            userDB: try UserDatabase(path: userDBPath),
            referenceDictionary: refDict,
            translator: translator,
            systemDictionary: sysDict
        )

        // 1. Missing word hits macOS system dictionary silently and caches
        let beforeSys = try service.lookupWord(surfaceForm: "serendipity")
        XCTAssertNil(beforeSys.dictionaryEntry)
        XCTAssertTrue(beforeSys.needsFallbackLookup)

        let afterSys = try await service.resolveFallbackLookup(for: "serendipity")
        XCTAssertEqual(afterSys.dictionaryEntry?.source, .appleSystemDictionary)
        XCTAssertTrue(afterSys.dictionaryEntry?.zhBrief.contains("機緣巧合") == true)
        XCTAssertFalse(afterSys.needsFallbackLookup)
        XCTAssertEqual(sysDict.queriedTerms.count, 1)

        // 2. English-only offline entry gets supplemented via offline translation while keeping IPA/en
        let enOnlyBefore = try service.lookupWord(surfaceForm: "quiddity")
        XCTAssertNotNil(enOnlyBefore.dictionaryEntry)
        XCTAssertTrue(enOnlyBefore.needsFallbackLookup)

        let enOnlyAfter = try await service.resolveFallbackLookup(for: "quiddity")
        XCTAssertEqual(enOnlyAfter.dictionaryEntry?.source, .appleOfflineTranslation)
        XCTAssertEqual(enOnlyAfter.dictionaryEntry?.zhBrief, "本質；實質")
        XCTAssertEqual(enOnlyAfter.dictionaryEntry?.ipa, "/ˈkwɪd.ɪ.ti/")
        XCTAssertFalse(enOnlyAfter.needsFallbackLookup)

        // 3. Reopening the database reads directly from cache without re-querying adapters
        let reopenedSys = MockSystemDictionary(entries: [:])
        let reopenedTranslator = MockTranslator { _ in "不應被呼叫" }
        let reopenedService = ReadingService(
            userDB: try UserDatabase(path: userDBPath),
            referenceDictionary: refDict,
            translator: reopenedTranslator,
            systemDictionary: reopenedSys
        )

        let cachedSerendipity = try reopenedService.lookupWord(surfaceForm: "serendipity")
        XCTAssertEqual(cachedSerendipity.dictionaryEntry?.source, .appleSystemDictionary)
        XCTAssertFalse(cachedSerendipity.needsFallbackLookup)
        XCTAssertEqual(reopenedSys.queriedTerms.count, 0)

        let cachedQuiddity = try reopenedService.lookupWord(surfaceForm: "quiddity")
        XCTAssertEqual(cachedQuiddity.dictionaryEntry?.zhBrief, "本質；實質")
        XCTAssertEqual(reopenedTranslator.callCount, 0)

        // Fallback-cached entries can be collected into vocab library or marked as proper nouns
        try reopenedService.collectActiveWord(lemma: "serendipity", displayForm: "serendipity")
        try reopenedService.markAsProperNoun(lemma: "quiddity", displayForm: "Quiddity", note: "哲學術語")
        let vocabList = try reopenedService.listVocab(filter: .all)
        XCTAssertTrue(vocabList.contains(where: { $0.lemma == "serendipity" && $0.zhBrief.contains("機緣巧合") }))
        XCTAssertTrue(vocabList.contains(where: { $0.lemma == "quiddity" && $0.isProperNoun }))

        // 4. Graceful miss when neither system dictionary nor translator produces anything
        let miss = try await service.resolveFallbackLookup(for: "zzzznotaword")
        XCTAssertNil(miss.dictionaryEntry)
    }

    func testMultiWordPhraseAutoSelectionDowngradeExpansionAndLongestHighlight() async throws {
        let translator = MockTranslator { term in
            term.lowercased() == "large language model" ? "大型語言模型" : "繁中：\(term)"
        }
        let service = try TestFixtureBuilder.makeInMemoryService(translator: translator)

        // 1. Auto-frame inflected phrasal verb "gave up" -> "give up" (tapping either word)
        let phraseTokens = service.tokenize("She gave up, then gave hope.")
        let firstGave = try XCTUnwrap(phraseTokens.first(where: { $0.text == "gave" }))
        let upToken = try XCTUnwrap(phraseTokens.first(where: { $0.text == "up" }))
        let secondGave = try XCTUnwrap(phraseTokens.last(where: { $0.text == "gave" }))

        let tapGave = try service.resolveTapInSentence(tokens: phraseTokens, tappedTokenId: firstGave.id)
        XCTAssertEqual(tapGave.selectedSpan.surfaceText, "gave up")
        XCTAssertEqual(tapGave.selectedSpan.matchedLemma, "give up")
        XCTAssertEqual(tapGave.selectedSpan.wordTokenIds, [firstGave.id, upToken.id])
        XCTAssertEqual(tapGave.singleWordSpan.surfaceText, "gave")
        XCTAssertNotNil(tapGave.autoPhraseSpan)
        XCTAssertFalse(tapGave.canExpandRight) // comma blocks expansion past "up"

        let tapUp = try service.resolveTapInSentence(tokens: phraseTokens, tappedTokenId: upToken.id)
        XCTAssertEqual(tapUp.selectedSpan.matchedLemma, "give up")

        let phraseLookup = try service.lookupWord(surfaceForm: tapGave.selectedSpan.surfaceText)
        XCTAssertEqual(phraseLookup.lemma, "give up")
        XCTAssertEqual(phraseLookup.inflectionLabel, "過去式")
        XCTAssertEqual(phraseLookup.dictionaryEntry?.zhBrief, "放棄；戒除")

        // Downgrade to single word resolves "gave" -> "give"
        let singleLookup = try service.lookupWord(surfaceForm: tapGave.singleWordSpan.surfaceText)
        XCTAssertEqual(singleLookup.lemma, "give")
        XCTAssertEqual(singleLookup.dictionaryEntry?.zhBrief, "給；給予")

        // Punctuation boundary prevents cross-comma phrase matching
        let commaTokens = service.tokenize("She gave, up quickly.")
        let commaGave = try XCTUnwrap(commaTokens.first(where: { $0.text == "gave" }))
        let tapComma = try service.resolveTapInSentence(tokens: commaTokens, tappedTokenId: commaGave.id)
        XCTAssertNil(tapComma.autoPhraseSpan)
        XCTAssertEqual(tapComma.selectedSpan.surfaceText, "gave")
        XCTAssertFalse(tapComma.canExpandRight)

        // 2. Manual left/right expansion for unlisted multi-word proper noun + offline fallback cache
        let llmTokens = service.tokenize("A Large Language Model works.")
        let langTok = try XCTUnwrap(llmTokens.first(where: { $0.text == "Language" }))
        let tapLang = try service.resolveTapInSentence(tokens: llmTokens, tappedTokenId: langTok.id)
        XCTAssertEqual(tapLang.selectedSpan.surfaceText, "Language")
        XCTAssertTrue(tapLang.canExpandLeft)
        XCTAssertTrue(tapLang.canExpandRight)

        let expandedLeft = try XCTUnwrap(service.expandSpan(tokens: llmTokens, currentSpan: tapLang.selectedSpan, direction: .left))
        XCTAssertEqual(expandedLeft.span.surfaceText, "Large Language")
        let expandedBoth = try XCTUnwrap(service.expandSpan(tokens: llmTokens, currentSpan: expandedLeft.span, direction: .right))
        XCTAssertEqual(expandedBoth.span.surfaceText, "Large Language Model")

        let llmFallback = try await service.resolveFallbackLookup(for: expandedBoth.span.surfaceText)
        XCTAssertEqual(llmFallback.dictionaryEntry?.zhBrief, "大型語言模型")
        XCTAssertEqual(llmFallback.dictionaryEntry?.source, .appleOfflineTranslation)

        try service.markAsProperNoun(lemma: expandedBoth.span.matchedLemma, displayForm: "Large Language Model", note: "大型語言模型")
        // Now tapping "Language" auto-frames the saved 3-word proper noun!
        let tapSavedLlm = try service.resolveTapInSentence(tokens: llmTokens, tappedTokenId: langTok.id)
        XCTAssertEqual(tapSavedLlm.selectedSpan.surfaceText, "Large Language Model")
        XCTAssertEqual(tapSavedLlm.selectedSpan.wordTokenIds.count, 3)

        // 3. Independent familiarity & longest-match highlight priority
        try service.setFamiliarity(lemma: "give", familiarity: .mastered)
        try service.setFamiliarity(lemma: "give up", familiarity: .unknown)

        let highlights = try service.highlightStyles(forTokens: phraseTokens)
        XCTAssertEqual(highlights[firstGave.id], .unknown)
        XCTAssertEqual(highlights[upToken.id], .unknown)
        XCTAssertEqual(highlights[secondGave.id], .mastered)

        let batchHighlights = try service.highlightStylesByUnit(forTokenGroups: [1: phraseTokens, 2: llmTokens])
        XCTAssertEqual(batchHighlights[1]?[firstGave.id], .unknown)
        XCTAssertEqual(batchHighlights[1]?[upToken.id], .unknown)
        XCTAssertEqual(batchHighlights[1]?[secondGave.id], .mastered)
        XCTAssertEqual(batchHighlights[2]?[langTok.id], .properNoun)
    }

    func testLookupHistoryFiveStepSlidingWindow() {
        var history = LookupHistory()
        XCTAssertTrue(history.isEmpty)
        XCTAssertFalse(history.trimmed)

        let items = (1...7).map { LookupItem(surfaceForm: "word\($0)", lemma: "word\($0)") }

        // Push 1..5 -> full window without trimming
        for item in items[0..<5] {
            history.push(item)
        }
        XCTAssertEqual(history.entries.map(\.lemma), ["word1", "word2", "word3", "word4", "word5"])
        XCTAssertFalse(history.trimmed)

        // Consecutive duplicate is ignored
        history.push(items[4])
        XCTAssertEqual(history.entries.map(\.lemma), ["word1", "word2", "word3", "word4", "word5"])
        XCTAssertFalse(history.trimmed)

        // Push 6 -> slides window to [2, 3, 4, 5, 6] and sets trimmed = true
        history.push(items[5])
        XCTAssertEqual(history.entries.map(\.lemma), ["word2", "word3", "word4", "word5", "word6"])
        XCTAssertTrue(history.trimmed)

        // Push 7 -> slides window to [3, 4, 5, 6, 7]
        history.push(items[6])
        XCTAssertEqual(history.entries.map(\.lemma), ["word3", "word4", "word5", "word6", "word7"])
        XCTAssertTrue(history.trimmed)

        // Pop steps back one level
        let popped = history.pop()
        XCTAssertEqual(popped?.lemma, "word6")
        XCTAssertEqual(history.entries.map(\.lemma), ["word3", "word4", "word5", "word6"])

        // JumpTo truncates after target index
        let jumped = history.jumpTo(index: 1)
        XCTAssertEqual(jumped?.lemma, "word4")
        XCTAssertEqual(history.entries.map(\.lemma), ["word3", "word4"])

        // Clear resets state
        history.clear()
        XCTAssertTrue(history.isEmpty)
        XCTAssertFalse(history.trimmed)
    }

    // MARK: - 4. Vocab Collection, Familiarity, Extended Words & Proper Nouns (#6, #7)

    func testVocabCollectionAutoImportsExtendedWordsAndSupportsDowngrade() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // Initial vocab DB is completely empty.
        let initialCounts = try service.vocabCounts()
        XCTAssertEqual(initialCounts.all, 0)

        // Collect active word `adapt`:
        // - Defaults to `.unknown`
        // - Imports all 4 pos_family, capped 3 synonyms (not 4th `tailor`), capped 3 confusables (not 4th `apt`)
        let adapt = try service.collectActiveWord(lemma: "adapt")
        XCTAssertEqual(adapt.entryKind, .active)
        XCTAssertEqual(adapt.familiarity, .unknown)

        let countsAfterAdapt = try service.vocabCounts()
        XCTAssertEqual(countsAfterAdapt.unknown, 1)
        XCTAssertEqual(countsAfterAdapt.posFamily, 4) // 4 pos_family
        XCTAssertEqual(countsAfterAdapt.related, 6)   // 3 synonyms + 3 confusables
        XCTAssertEqual(countsAfterAdapt.all, 11)

        // Verify related word carries source attribution (`extendedSourceLemma == "adapt"`).
        let adoptLookup = try service.lookupWord(surfaceForm: "adopted")
        XCTAssertEqual(adoptLookup.lemma, "adopt")
        XCTAssertEqual(adoptLookup.generalEntry?.entryKind, .related)
        XCTAssertEqual(adoptLookup.extendedSourceLemma, "adapt")

        // Verify 4th synonym (`tailor`) and 4th confusable (`apt`) were NOT imported.
        let tailorLookup = try service.lookupWord(surfaceForm: "tailor")
        XCTAssertNil(tailorLookup.generalEntry)
        let aptLookup = try service.lookupWord(surfaceForm: "apt")
        XCTAssertNil(aptLookup.generalEntry)

        // Upgrade familiarity to mastered, then downgrade back to learning & unknown.
        let mastered = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered)
        XCTAssertEqual(mastered.familiarity, .mastered)
        XCTAssertEqual(try service.vocabCounts().mastered, 1)
        XCTAssertEqual(try service.vocabCounts().unknown, 0)

        let downgraded = try service.setFamiliarity(lemma: "adapt", familiarity: .learning)
        XCTAssertEqual(downgraded.familiarity, .learning)
        XCTAssertEqual(try service.vocabCounts().learning, 1)
        XCTAssertEqual(try service.vocabCounts().mastered, 0)

        // Promote related word `adopt` -> active `.unknown`.
        let promoted = try service.collectActiveWord(lemma: "adopt")
        XCTAssertEqual(promoted.entryKind, .active)
        XCTAssertEqual(promoted.familiarity, .unknown)
        XCTAssertNil(promoted.extendedSourceLemma)
        XCTAssertEqual(try service.vocabCounts().related, 5)
        XCTAssertEqual(try service.vocabCounts().posFamily, 4)
        XCTAssertEqual(try service.vocabCounts().unknown, 1)
    }

    func testProperNounBidirectionalLinkAndIgnoredExclusion() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // Mark `Transformer` as proper noun before collecting general `transformer`.
        let proper = try service.markAsProperNoun(
            lemma: "transformer",
            displayForm: "Transformer",
            note: "AI 深度學習架構"
        )
        XCTAssertTrue(proper.isProperNoun)
        XCTAssertEqual(proper.displayForm, "Transformer")
        XCTAssertEqual(proper.properNote, "AI 深度學習架構")

        // Even before general `transformer` is collected, detail & lookup MUST expose general counterpart!
        let properDetailBefore = try service.vocabDetail(lemma: "transformer", isProperNoun: true)
        XCTAssertEqual(properDetailBefore.relatedGroups.properCounterparts.count, 1)
        XCTAssertEqual(properDetailBefore.relatedGroups.properCounterparts.first?.english, "transformer")
        XCTAssertEqual(properDetailBefore.relatedGroups.properCounterparts.first?.zhBrief, "變壓器")
        XCTAssertEqual(properDetailBefore.relatedGroups.properCounterparts.first?.isProperNoun, false)

        // Update proper noun note.
        let updatedProper = try service.updateProperNounNote(lemma: "transformer", note: "注意力機制神經網路架構")
        XCTAssertEqual(updatedProper.properNote, "注意力機制神經網路架構")

        // Collect general `transformer` as active — both rows coexist cleanly!
        let general = try service.collectActiveWord(lemma: "transformer")
        XCTAssertFalse(general.isProperNoun)
        XCTAssertEqual(general.entryKind, .active)

        let counts = try service.vocabCounts()
        XCTAssertEqual(counts.properNoun, 1)
        XCTAssertEqual(counts.unknown, 1)
        XCTAssertEqual(counts.all, 2)

        // Bidirectional detail from general -> proper noun
        let generalDetail = try service.vocabDetail(lemma: "transformer", isProperNoun: false)
        XCTAssertEqual(generalDetail.relatedGroups.properCounterparts.count, 1)
        XCTAssertEqual(generalDetail.relatedGroups.properCounterparts.first?.english, "Transformer")
        XCTAssertEqual(generalDetail.relatedGroups.properCounterparts.first?.zhBrief, "注意力機制神經網路架構")
        XCTAssertEqual(generalDetail.relatedGroups.properCounterparts.first?.isProperNoun, true)

        // Ignored words never highlight and are excluded from all counts & listings.
        _ = try service.markAsIgnored(lemma: "model")
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "models"), .none)
        XCTAssertEqual(try service.vocabCounts().all, 2)
        XCTAssertTrue(try service.listVocab(filter: .all, searchQuery: "model").isEmpty)
        XCTAssertTrue(try service.lookupWord(surfaceForm: "model").isIgnored)

        // Unignore clears ignored state cleanly.
        try service.unignore(lemma: "model")
        XCTAssertFalse(try service.lookupWord(surfaceForm: "model").isIgnored)
    }

    // MARK: - 5. All 5 Highlight Styles & Extended Toggle (#7)

    func testAllFiveHighlightStylesAndExtendedToggle() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // 1. Unknown (active default)
        _ = try service.collectActiveWord(lemma: "adapt")
        // 2. Learning
        _ = try service.setFamiliarity(lemma: "reshape", familiarity: .learning)
        // 3. Mastered
        _ = try service.setFamiliarity(lemma: "go", familiarity: .mastered)
        // 4. Extended (`adopt` came from `adapt`)
        // 5. Proper noun + general coexistence (`Transformer` vs `transformer`)
        _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "AI 架構")
        _ = try service.collectActiveWord(lemma: "transformer")
        // Ignored
        _ = try service.markAsIgnored(lemma: "language")

        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adapted", showExtendedHighlights: true), .unknown)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "reshaped", showExtendedHighlights: true), .learning)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "went", showExtendedHighlights: true), .mastered)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adopted", showExtendedHighlights: true), .related)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "adopted", showExtendedHighlights: false), .none)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "Transformer", showExtendedHighlights: true), .properNoun)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "transformer", showExtendedHighlights: true), .unknown)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "language", showExtendedHighlights: true), .none)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "uncollected", showExtendedHighlights: true), .none)

        // Unified case gate (#88):
        // - Dictionary-colliding proper noun ("model") requires proper surface casing.
        // - OOV proper noun ("kubernetes") highlights as `.properNoun` even in lowercase when no general entry exists.
        _ = try service.markAsProperNoun(lemma: "model", displayForm: "ModelX", note: "專名")
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "Model", showExtendedHighlights: true), .properNoun)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "model", showExtendedHighlights: true), .none)
        _ = try service.markAsProperNoun(lemma: "kubernetes", displayForm: "Kubernetes", note: "容器編排平台")
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "kubernetes", showExtendedHighlights: true), .properNoun)

        // Batch token highlighter
        let tokens = service.tokenize("Transformer went and adopted.")
        let styles = try service.highlightStyles(forTokens: tokens, showExtendedHighlights: true)
        let byText = Dictionary(uniqueKeysWithValues: tokens.filter(\.isWord).map { ($0.text, styles[$0.id]) })
        XCTAssertEqual(byText["Transformer"], .properNoun)
        XCTAssertEqual(byText["went"], .mastered)
        XCTAssertEqual(byText["adopted"], .related)
    }

    // MARK: - 6. Vocab Library Search, Filters & Source Sentences (#8)

    func testVocabLibraryFiltersSearchAndSourceSentenceReverseLookup() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        let article = try service.importArticle(
            title: "How Transformer Reshaped Language",
            rawBody: "Researchers went beyond old limits. Teams adapted quickly to new models."
        )

        _ = try service.collectActiveWord(lemma: "adapt") // 1 unknown + 10 extended
        _ = try service.setFamiliarity(lemma: "reshape", familiarity: .learning)
        _ = try service.setFamiliarity(lemma: "go", familiarity: .mastered)
        _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "神經網路架構")
        _ = try service.markAsIgnored(lemma: "language")

        let counts = try service.vocabCounts()
        XCTAssertEqual(counts.unknown, 1)
        XCTAssertEqual(counts.learning, 1)
        XCTAssertEqual(counts.mastered, 1)
        XCTAssertEqual(counts.posFamily, 4)
        XCTAssertEqual(counts.related, 6)
        XCTAssertEqual(counts.properNoun, 1)
        XCTAssertEqual(counts.all, 14)

        XCTAssertEqual(try service.listVocab(filter: .unknown).map(\.lemma), ["adapt"])
        XCTAssertEqual(try service.listVocab(filter: .learning).map(\.lemma), ["reshape"])
        XCTAssertEqual(try service.listVocab(filter: .mastered).map(\.lemma), ["go"])
        XCTAssertEqual(try service.listVocab(filter: .properNoun).map(\.displayForm), ["Transformer"])
        XCTAssertEqual(try service.listVocab(filter: .posFamily).count, 4)
        XCTAssertEqual(try service.listVocab(filter: .related).count, 6)

        // English search
        let enSearch = try service.listVocab(filter: .all, searchQuery: "reshap")
        XCTAssertEqual(enSearch.map(\.lemma), ["reshape"])

        // Chinese zhBrief search
        let zhSearch = try service.listVocab(filter: .all, searchQuery: "重塑")
        XCTAssertEqual(zhSearch.map(\.lemma), ["reshape"])

        // Chinese proper noun note search
        let noteSearch = try service.listVocab(filter: .all, searchQuery: "神經網路")
        XCTAssertEqual(noteSearch.map(\.displayForm), ["Transformer"])

        // Source sentence reverse lookup includes Title (focusIndex 0) and inflected matches!
        let reshapeDetail = try service.vocabDetail(lemma: "reshape", isProperNoun: false)
        XCTAssertEqual(reshapeDetail.sourceSentences.count, 1)
        XCTAssertEqual(reshapeDetail.sourceSentences[0].articleId, article.id)
        XCTAssertEqual(reshapeDetail.sourceSentences[0].focusIndex, 0)
        XCTAssertTrue(reshapeDetail.sourceSentences[0].isTitle)
        XCTAssertEqual(reshapeDetail.sourceSentences[0].matchedSurfaceForms, ["Reshaped"])

        let goDetail = try service.vocabDetail(lemma: "go", isProperNoun: false)
        XCTAssertEqual(goDetail.sourceSentences.count, 1)
        XCTAssertEqual(goDetail.sourceSentences[0].focusIndex, 1)
        XCTAssertEqual(goDetail.sourceSentences[0].matchedSurfaceForms, ["went"])

        // Related words format: "英文 中文 詞性"
        let adaptDetail = try service.vocabDetail(lemma: "adapt", isProperNoun: false)
        XCTAssertEqual(adaptDetail.relatedGroups.posFamily.count, 4)
        XCTAssertEqual(adaptDetail.relatedGroups.synonyms.count, 3)
        XCTAssertEqual(adaptDetail.relatedGroups.confusables.count, 3)
        let firstConfusable = adaptDetail.relatedGroups.confusables.first
        XCTAssertEqual(firstConfusable?.formattedDisplay, "adopt 採用；收養 動")
    }

    // MARK: - 7. Preferences, Licenses & Real File-Based SQLite Backup/Restore (#9)

    func testPreferencesLicensesAndFileBasedSQLiteBackupRestore() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReadingCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let liveDBURL = tempDir.appendingPathComponent("user.sqlite")
        let backupURL = tempDir.appendingPathComponent("backup.sqlite")
        let invalidBackupURL = tempDir.appendingPathComponent("not-a-db.txt")
        try Data("plain text".utf8).write(to: invalidBackupURL)

        let refDict = try TestFixtureBuilder.makeSampleReferenceDictionary()
        let userDB = try UserDatabase(path: liveDBURL.path)
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            translator: MockTranslator()
        )

        // Default preferences
        let defaultPrefs = try service.getPreferences()
        XCTAssertEqual(defaultPrefs, AppPreferences(theme: .paper, fontSize: .standard, showExtendedHighlights: true))

        // Licenses metadata
        XCTAssertEqual(service.dictionaryLicenses().count, 2)

        // Populate data
        let customPrefs = AppPreferences(theme: .dark, fontSize: .large, showExtendedHighlights: false)
        try service.savePreferences(customPrefs)
        let article = try service.importArticle(title: "Backup Test", rawBody: "Models adapt fast. They went far.")
        _ = try service.updateFocus(articleId: article.id, focusIndex: 2)
        _ = try await service.translateFocusUnit(articleId: article.id, focusIndex: 1)
        _ = try service.collectActiveWord(lemma: "adapt")
        _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "備份筆記")

        // Export live WAL SQLite backup
        try service.exportBackup(to: backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        // Mutate and wipe live DB
        try service.deleteArticle(id: article.id)
        try service.removeGeneralEntry(lemma: "adapt")
        try service.removeProperNoun(lemma: "transformer")
        try service.savePreferences(AppPreferences(theme: .light, fontSize: .small, showExtendedHighlights: true))
        XCTAssertTrue(try service.listArticles().isEmpty)

        // Invalid backup must throw without corrupting live DB
        XCTAssertThrowsError(try service.importBackup(from: invalidBackupURL)) { error in
            guard case ReadingCoreError.invalidBackupFile = error else {
                XCTFail("Expected invalidBackupFile, got \(error)")
                return
            }
        }

        // Import valid backup and verify full restoration immediately!
        try service.importBackup(from: backupURL)

        let restoredArticles = try service.listArticles()
        XCTAssertEqual(restoredArticles.count, 1)
        XCTAssertEqual(restoredArticles[0].title, "Backup Test")
        XCTAssertEqual(restoredArticles[0].progressPercent, 100)
        XCTAssertNotNil(try service.cachedTranslation(articleId: article.id, focusIndex: 1))
        XCTAssertEqual(try service.getPreferences(), customPrefs)

        let restoredProper = try service.vocabDetail(lemma: "transformer", isProperNoun: true)
        XCTAssertEqual(restoredProper.entry?.properNote, "備份筆記")
        XCTAssertEqual(try service.vocabCounts().unknown, 1)
        XCTAssertEqual(try service.vocabCounts().properNoun, 1)
    }

    // MARK: - 8. Cross-Layer Integration with Real `data/sample_reference.sqlite`

    func testRealSampleReferenceDictionaryIntegration() throws {
        // Resolve repo root from Tests/ReadingCoreTests/Unit/ReadingCoreTests.swift -> repoRoot/data/sample_reference.sqlite
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // ReadingCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let sampleDBURL = repoRoot.appendingPathComponent("data/sample_reference.sqlite")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: sampleDBURL.path),
            "Expected data/sample_reference.sqlite at \(sampleDBURL.path)"
        )

        let service = try ReadingService(userDBPath: ":memory:", referenceDBPath: sampleDBURL.path)

        // 1. Irregular inflection reverse lookup: went -> go
        let went = try service.lookupWord(surfaceForm: "went")
        XCTAssertEqual(went.lemma, "go")
        XCTAssertEqual(went.inflectionLabel, "過去式")
        XCTAssertFalse(went.dictionaryEntry?.zhBrief.isEmpty ?? true)

        // 2. Inflection reverse lookup: reshaped -> reshape
        let reshaped = try service.lookupWord(surfaceForm: "reshaped")
        XCTAssertEqual(reshaped.lemma, "reshape")
        XCTAssertFalse(reshaped.dictionaryEntry?.zhBrief.isEmpty ?? true)

        // 3. Collect active word `adapt` -> auto-creates pos_family & related words & every related item has english/zhBrief/pos
        _ = try service.collectActiveWord(lemma: "adapt")
        let adaptCounts = try service.vocabCounts()
        XCTAssertGreaterThan(adaptCounts.posFamily + adaptCounts.related, 0)

        let adaptDetail = try service.vocabDetail(lemma: "adapt", isProperNoun: false)
        let allRelated = adaptDetail.relatedGroups.posFamily
            + adaptDetail.relatedGroups.synonyms
            + adaptDetail.relatedGroups.confusables
        XCTAssertFalse(allRelated.isEmpty)
        for item in allRelated {
            XCTAssertFalse(item.english.isEmpty, "Related item missing english: \(item)")
            XCTAssertFalse(item.zhBrief.isEmpty, "Related item missing zhBrief: \(item)")
            XCTAssertFalse(item.pos.isEmpty, "Related item missing pos: \(item)")
        }

        // 4. Proper noun `Transformer` <-> general `transformer` bidirectional counterpart
        _ = try service.markAsProperNoun(
            lemma: "transformer",
            displayForm: "Transformer",
            note: "基於注意力機制的深度學習架構"
        )
        let properDetail = try service.vocabDetail(lemma: "transformer", isProperNoun: true)
        XCTAssertTrue(
            properDetail.relatedGroups.properCounterparts.contains(where: {
                $0.lemma == "transformer" && !$0.isProperNoun && !$0.zhBrief.isEmpty
            })
        )

        let generalDetail = try service.vocabDetail(lemma: "transformer", isProperNoun: false)
        XCTAssertTrue(
            generalDetail.relatedGroups.properCounterparts.contains(where: {
                $0.lemma == "transformer" && $0.isProperNoun && $0.english == "Transformer"
            })
        )

        // 5. Open-source licenses parsed from real reference DB metadata
        let licenses = service.dictionaryLicenses()
        XCTAssertFalse(licenses.isEmpty)
        XCTAssertTrue(licenses.allSatisfy { !$0.name.isEmpty && !$0.license.isEmpty })
    }

    // MARK: - 9. Inflection Base Links for Independent-Meaning Inflections (#17)

    func testIndependentMeaningInflectionProvidesBaseLemmaLink() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // Pure grammatical inflection ("built") maps directly to base lemma ("build")
        let built = try service.lookupWord(surfaceForm: "built")
        XCTAssertEqual(built.lemma, "build")
        XCTAssertEqual(built.inflectionLabel, "過去式")
        XCTAssertTrue(built.inflectionBaseLinks.isEmpty)

        // Independent-meaning inflection ("building") shows its own noun entry AND links back to verb lemma "build"
        let building = try service.lookupWord(surfaceForm: "building")
        XCTAssertEqual(building.lemma, "building")
        XCTAssertEqual(building.dictionaryEntry?.zhBrief, "建築物；建設")
        XCTAssertEqual(building.inflectionBaseLinks.count, 1)
        XCTAssertEqual(building.inflectionBaseLinks.first?.lemma, "build")
        XCTAssertEqual(building.inflectionBaseLinks.first?.formLabel, "現在分詞")
        XCTAssertEqual(building.inflectionBaseLinks.first?.zhBrief, "建造；建立")
        XCTAssertEqual(building.inflectionBaseLinks.first?.primaryPos, "動")
    }

    // MARK: - Issue #221: LookupHistory Origin Inheritance & Inflection Reverse Lookup

    func testLookupHistoryPreservesArticleOriginInheritanceAndPop() {
        var history = LookupHistory()
        XCTAssertFalse(history.preservesArticleOrigin, "Empty history has no article origin")

        // Root lookup preserves article origin even if caller omits preservesArticleOrigin
        history.push(LookupItem(surfaceForm: "building", lemma: "building"))
        XCTAssertTrue(history.preservesArticleOrigin)

        // Pushing the exact same root item with default false must still dedupe
        history.push(LookupItem(surfaceForm: "building", lemma: "building"))
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertTrue(history.preservesArticleOrigin)

        // Direct inflection -> base lookup keeps article origin
        history.push(LookupItem(surfaceForm: "build", lemma: "build", preservesArticleOrigin: true))
        XCTAssertTrue(history.preservesArticleOrigin)

        // Chaining to a related word breaks article origin preservation
        history.push(LookupItem(surfaceForm: "construct", lemma: "construct", preservesArticleOrigin: false))
        XCTAssertFalse(history.preservesArticleOrigin)

        // Following "查看原型" after a related word MUST stay false
        history.push(LookupItem(surfaceForm: "make", lemma: "make", preservesArticleOrigin: true))
        XCTAssertFalse(history.preservesArticleOrigin)

        // Popping back restores each layer's recorded inheritance state
        history.pop()
        XCTAssertEqual(history.current?.lemma, "construct")
        XCTAssertFalse(history.preservesArticleOrigin)

        history.pop()
        XCTAssertEqual(history.current?.lemma, "build")
        XCTAssertTrue(history.preservesArticleOrigin)

        history.pop()
        XCTAssertEqual(history.current?.lemma, "building")
        XCTAssertTrue(history.preservesArticleOrigin)

        // Sliding window trimming preserves non-origin state once root is evicted
        var trimmedHistory = LookupHistory()
        trimmedHistory.push(LookupItem(surfaceForm: "w0", lemma: "w0", preservesArticleOrigin: true))
        trimmedHistory.push(LookupItem(surfaceForm: "w1", lemma: "w1", preservesArticleOrigin: false))
        for i in 2...5 {
            trimmedHistory.push(LookupItem(surfaceForm: "w\(i)", lemma: "w\(i)", preservesArticleOrigin: true))
        }
        XCTAssertTrue(trimmedHistory.trimmed)
        XCTAssertEqual(trimmedHistory.entries.count, 5)
        XCTAssertFalse(trimmedHistory.preservesArticleOrigin)
        let rebuilt = LookupHistory(entries: trimmedHistory.entries, trimmed: trimmedHistory.trimmed)
        XCTAssertFalse(rebuilt.preservesArticleOrigin)
    }

    func testInflectionBaseLemmasAndSourceSentenceReverseLookup() throws {
        // 1. Dedicated reference DB with `build`, `building`, `builder` (builder is NOT an inflection of build)
        let refDB = try SQLiteDatabase(path: ":memory:")
        try refDB.execute("""
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL,
                primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL,
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL,
                word_freq REAL NOT NULL DEFAULT 0
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL,
                PRIMARY KEY (form, lemma)
            );
            CREATE INDEX idx_inflections_form ON inflections(form);
            CREATE TABLE relations (
                source_lemma TEXT NOT NULL,
                target_lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                rank INTEGER NOT NULL
            );
            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """)
        let entries: [(String, String, String)] = [
            ("build", "動", "建造"),
            ("building", "名", "建築物"),
            ("builder", "名", "建築者")
        ]
        for (lemma, pos, zh) in entries {
            try refDB.execute(
                "INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq) VALUES (?, '', ?, ?, '[]', '[]', '[]', 5.0);",
                bindings: [.text(lemma), .text(pos), .text(zh)]
            )
        }
        try refDB.execute(
            "INSERT INTO inflections (form, lemma, form_label) VALUES ('building', 'build', '現在分詞'), ('built', 'build', '過去式');"
        )
        let refDict = ReferenceDictionary(database: refDB)

        // Empty input returns empty safely
        XCTAssertEqual(refDict.inflectionBaseLemmas(forSurfaceForms: []), [:])
        // Handles mixed case, curly possessive apostrophe, and >250 chunking
        var batchInputs = (0..<260).map { "word\($0)" }
        batchInputs.append("Building")
        batchInputs.append("building’s")
        batchInputs.append("builder")
        let baseMap = refDict.inflectionBaseLemmas(forSurfaceForms: batchInputs)
        XCTAssertEqual(baseMap["building"], ["build"])
        XCTAssertEqual(baseMap["building's"], ["build"])
        XCTAssertNil(baseMap["builder"], "Derived noun 'builder' must not be treated as an inflection of 'build'")

        // Missing inflections table must return [:] safely without crashing
        let minimalDB = try SQLiteDatabase(path: ":memory:")
        let minimalRef = ReferenceDictionary(database: minimalDB)
        XCTAssertEqual(minimalRef.inflectionBaseLemmas(forSurfaceForms: ["building"]), [:])

        // 2. Service reverse lookup, article filter, dedupe, and origin grouping
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"), referenceDictionary: refDict)
        let artInflectionOnly = try service.importArticle(
            title: "Inflection Only",
            rawBody: "Building resilient teams takes patience."
        )
        let artBothForms = try service.importArticle(
            title: "Both Forms",
            rawBody: "Building trust helps us build better software."
        )
        let artDerivedOnly = try service.importArticle(
            title: "Derived Only",
            rawBody: "Every builder loves clean blueprints."
        )

        let entry = try service.collectActiveWord(
            lemma: "build",
            displayForm: "build",
            origin: .article(articleId: artInflectionOnly.id, focusIndex: 1)
        )
        let detail = try service.vocabDetail(lemma: "build")

        // Sentence with only "Building" matches "build" and preserves original casing
        let infMatch = try XCTUnwrap(detail.sourceSentences.first(where: { $0.articleId == artInflectionOnly.id }))
        XCTAssertTrue(infMatch.matchedSurfaceForms.contains("Building"))

        // Origin article is promoted to first with isPrimaryOriginSentence == true
        let groups = ReadingService.groupSourceSentences(detail.sourceSentences, entry: entry)
        XCTAssertEqual(groups.first?.articleId, artInflectionOnly.id)
        XCTAssertEqual(groups.first?.isPrimaryOriginSentence, true)

        // Sentence containing both "Building" and "build" produces ONLY one sentence card
        let bothMatches = detail.sourceSentences.filter { $0.articleId == artBothForms.id && !$0.isTitle }
        XCTAssertEqual(bothMatches.count, 1, "Same sentence containing both 'Building' and 'build' must not duplicate")
        XCTAssertTrue(bothMatches[0].matchedSurfaceForms.contains("Building"))
        XCTAssertTrue(bothMatches[0].matchedSurfaceForms.contains("build"))

        // Derived word "builder" must NOT falsely match "build"
        XCTAssertFalse(detail.sourceSentences.contains(where: { $0.articleId == artDerivedOnly.id }))

        // Article filter in queryVocab hits article containing only "Building"
        let filteredInf = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(articleFilter: .article(id: artInflectionOnly.id))
        )
        XCTAssertEqual(filteredInf.items.map(\.lemma), ["build"])

        let filteredDerived = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(articleFilter: .article(id: artDerivedOnly.id))
        )
        XCTAssertTrue(filteredDerived.items.isEmpty)
    }

    // MARK: - 10. Mac System Dictionary Structured Parsing & Per-POS Merge (#16)

    func testSystemDictionaryParserFormatsAndSafeFallback() throws {
        // 1. Real macOS Traditional Chinese (Yahoo! / 譯典通) format with IPA, brackets, examples, and thesaurus tail
        let twRaw = """
        thinking | 美 ˈθɪŋkɪŋ | | 英 ˈθiŋkiŋ | a. 思想的；有理性的；好思考的 ▸ Any thinking person would not have accepted such a condition.任何一個有思想的人都不會接受這個條件。 n. ［不可數名詞。通常不與a/an/one連用, 無複數］1 思想，思考 ▸ I have to do some thinking before making a decision.我得先思考一下，然後才好作決定。 2 意見，想法 think的動詞現在分詞、動名詞 (→ think) 片語 to sb.'s thinking 據某人的看法 同義a. 合理的rational 反義a. unthinking 同義參見sentiment, thought2
        """
        let parsedTW = try XCTUnwrap(SystemDictionaryParser.parse(raw: twRaw, headword: "thinking"))
        XCTAssertEqual(parsedTW.definitions.map(\.pos), ["形", "名"])
        XCTAssertFalse(parsedTW.definitions[0].zh.contains("ˈθɪŋkɪŋ"))
        XCTAssertFalse(parsedTW.definitions[0].zh.contains("Any thinking person"))
        XCTAssertFalse(parsedTW.definitions[0].zh.contains("同義參見"))
        XCTAssertTrue(parsedTW.definitions[0].zh.contains("思想的"))
        XCTAssertFalse(parsedTW.definitions[1].zh.contains("不可數名詞"))
        XCTAssertFalse(parsedTW.definitions[1].zh.contains("→ think"))
        XCTAssertTrue(parsedTW.definitions[1].zh.contains("思想"))
        XCTAssertGreaterThanOrEqual(parsedTW.examples.count, 2)
        XCTAssertTrue(parsedTW.examples[0].en.contains("Any thinking person"))
        XCTAssertTrue(parsedTW.examples[0].zh.contains("任何一個有思想的人"))

        // 2. macOS Phrase entry without explicit POS (`take in`)
        let phraseRaw = """
        take in 1 讓……進入；接受 ▸ The club took in a new member last week.俱樂部上星期又吸收了一名新會員。 2 改小；改短 ▸ The dress needs to be taken in a bit.這洋裝需要稍微改小一點。 同義參見compass, encircle
        """
        let parsedPhrase = try XCTUnwrap(SystemDictionaryParser.parse(raw: phraseRaw, headword: "take in"))
        XCTAssertEqual(parsedPhrase.definitions.count, 1)
        XCTAssertEqual(parsedPhrase.definitions[0].pos, "片")
        XCTAssertTrue(parsedPhrase.definitions[0].zh.contains("接受"))
        XCTAssertTrue(parsedPhrase.definitions[0].zh.contains("改小"))
        XCTAssertFalse(parsedPhrase.definitions[0].zh.contains("同義參見"))
        XCTAssertEqual(parsedPhrase.examples.count, 2)

        // 3. Simplified Chinese Oxford Bilingual format -> auto converted to Taiwan Traditional Chinese
        let scRaw = """
        software /ˈsɒftweə(r)/ noun 1 软件；程序 ▸ Modern software runs on mobile networks. 现代软件运行在移动网络上。 adjective 1 默认的；基于信息的 DERIVATIVES softwarized
        """
        let parsedSC = try XCTUnwrap(SystemDictionaryParser.parse(raw: scRaw, headword: "software"))
        XCTAssertEqual(parsedSC.definitions.map(\.pos), ["名", "形"])
        XCTAssertTrue(parsedSC.definitions[0].zh.contains("軟體"))
        XCTAssertTrue(parsedSC.definitions[0].zh.contains("程式"))
        XCTAssertTrue(parsedSC.definitions[1].zh.contains("預設"))
        XCTAssertTrue(parsedSC.definitions[1].zh.contains("資訊"))
        XCTAssertEqual(parsedSC.examples.count, 1)
        XCTAssertTrue(parsedSC.examples[0].zh.contains("軟體"))

        // 4. Pure English / unrecognized format -> safely returns nil so Layer 3 can take over
        let enOnlyRaw = "critical | ˈkrɪtɪk(ə)l | adjective 1 expressing adverse or disapproving comments or judgements."
        XCTAssertNil(SystemDictionaryParser.parse(raw: enOnlyRaw, headword: "critical"))

        // 5. Combining-mark UTF-16 safety & numbers/POS-words inside examples must NOT truncate or create bogus senses
        let edgeRaw = "item | 美 ˈaɪtəm\u{0323} | n. 1. 項目；條目 ▸ There are 2 verb items on this noun list.這份清單上有 2 個項目。"
        let parsedEdge = try XCTUnwrap(SystemDictionaryParser.parse(raw: edgeRaw, headword: "item"))
        XCTAssertEqual(parsedEdge.definitions.map(\.pos), ["名"])
        XCTAssertEqual(parsedEdge.definitions[0].zh, "項目；條目")
        XCTAssertEqual(parsedEdge.examples.count, 1)
        XCTAssertTrue(parsedEdge.examples[0].en.contains("2 verb items"))
        XCTAssertTrue(parsedEdge.examples[0].zh.contains("2 個項目。"))
    }

    func testPerPOSMissingChineseDetectionAndSystemDictionaryMerge() throws {
        let sysDict = MockSystemDictionary(entries: [
            "critical": "critical | 美 ˈkrɪtɪkḷ | | 英 ˈkritikǝl | a. 1 批評的，挑剔的 n. 1 臨界值；關鍵因素 ▸ This threshold is a critical in the model.這個門檻是模型中的關鍵因素。 同義參見crucial"
        ])
        let service = try TestFixtureBuilder.makeInMemoryService(systemDictionary: sysDict)

        // Before fallback: `critical` has adj="關鍵的" and noun="" -> still needs fallback!
        let before = try service.lookupWord(surfaceForm: "critical")
        XCTAssertTrue(before.needsFallbackLookup)
        XCTAssertEqual(before.dictionaryEntry?.missingChineseDefinitions.map(\.pos), ["名"])

        // After Layer 2 system dictionary fallback: ONLY noun is filled; adj stays "關鍵的"!
        let after = try service.trySystemDictionaryFallback(for: "critical")
        XCTAssertFalse(after.needsFallbackLookup)
        let defs = try XCTUnwrap(after.dictionaryEntry?.definitions)
        XCTAssertEqual(defs.count, 2)
        XCTAssertEqual(defs[0].pos, "形")
        XCTAssertEqual(defs[0].zh, "關鍵的") // Untouched!
        XCTAssertEqual(defs[1].pos, "名")
        XCTAssertTrue(defs[1].zh.contains("臨界值"))
        XCTAssertEqual(defs[1].en, "a critical value or factor") // Original English kept!
        XCTAssertEqual(after.dictionaryEntry?.examples.count, 1)
    }

    // MARK: - 11. Per-POS Apple Offline Translation Final Fallback (#18)

    func testPerPOSOfflineTranslationHandoffAndGracefulDegradation() async throws {
        // 1. System dictionary misses the missing noun POS of `critical` (only has adj) -> Layer 3 translates ONLY the noun's English gloss
        let partialSysDict = MockSystemDictionary(entries: [
            "critical": "critical | 美 ˈkrɪtɪkḷ | a. 1 批評的"
        ])
        let translator = MockTranslator { text in
            switch text {
            case "a critical value or factor": return "臨界值或關鍵因素"
            case "something given as a gift": return "作為禮物送出的東西"
            case "to introduce or show formally to an audience": return "正式介紹或呈現給觀眾"
            case "brand new phrase": return "全新片語"
            default: return ""
            }
        }
        let service = try TestFixtureBuilder.makeInMemoryService(
            translator: translator,
            systemDictionary: partialSysDict
        )

        let criticalAfter = try await service.resolveFallbackLookup(for: "critical")
        XCTAssertEqual(criticalAfter.dictionaryEntry?.source, .appleOfflineTranslation)
        XCTAssertFalse(criticalAfter.needsFallbackLookup)
        let critDefs = try XCTUnwrap(criticalAfter.dictionaryEntry?.definitions)
        XCTAssertEqual(critDefs[0].pos, "形")
        XCTAssertEqual(critDefs[0].zh, "關鍵的") // Existing clean Chinese untouched
        XCTAssertEqual(critDefs[1].pos, "名")
        XCTAssertEqual(critDefs[1].zh, "臨界值或關鍵因素")
        XCTAssertEqual(translator.receivedTexts, ["a critical value or factor"]) // Translated EN gloss, NOT bare word "critical"!

        // 2. Multi-POS word (`present`: noun + verb both missing Chinese) translates each POS's own English gloss independently
        let presentAfter = try await service.resolveFallbackLookup(for: "present")
        let presDefs = try XCTUnwrap(presentAfter.dictionaryEntry?.definitions)
        XCTAssertEqual(presDefs.count, 2)
        XCTAssertEqual(presDefs[0].pos, "名")
        XCTAssertEqual(presDefs[0].zh, "作為禮物送出的東西")
        XCTAssertEqual(presDefs[1].pos, "動")
        XCTAssertEqual(presDefs[1].zh, "正式介紹或呈現給觀眾")
        XCTAssertNotEqual(presDefs[0].zh, presDefs[1].zh)

        // 3. Unlisted new phrase (no English gloss) falls back to translating the phrase itself
        let phraseAfter = try await service.resolveFallbackLookup(for: "brand new phrase")
        XCTAssertEqual(phraseAfter.dictionaryEntry?.source, .appleOfflineTranslation)
        XCTAssertEqual(phraseAfter.dictionaryEntry?.zhBrief, "全新片語")

        // 4. Graceful degradation when offline translator throws (e.g. language pack not downloaded) or is unavailable
        final class FailingTranslator: SentenceTranslating, @unchecked Sendable {
            func translateToTraditionalChinese(_ text: String) async throws -> String {
                throw NSError(domain: "OfflineTranslationUnavailable", code: 1)
            }
        }
        let degradedService = try TestFixtureBuilder.makeInMemoryService(
            translator: FailingTranslator(),
            systemDictionary: MockSystemDictionary(entries: [:])
        )
        let degraded = try await degradedService.resolveFallbackLookup(for: "quiddity")
        XCTAssertNotNil(degraded.dictionaryEntry)
        XCTAssertEqual(degraded.dictionaryEntry?.definitions.first?.en, "the inherent nature or essence of someone or something")
        XCTAssertTrue(degraded.needsFallbackLookup)
    }

    // MARK: - 12. Fallback Cache Format Version Upgrade & Auto-Refresh (#20)

    func testFallbackCacheVersionUpgradeAndAutoRefresh() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReadingCoreCacheUpgrade-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let userDBPath = tmpDir.appendingPathComponent("legacy_user.sqlite").path

        // 1. Seed a legacy SQLite DB (pre-#20 schema: NO format_version column) with old 220-char messy fallback rows
        do {
            let legacyDB = try SQLiteDatabase(path: userDBPath, readOnly: false)
            try legacyDB.execute(
                """
                CREATE TABLE fallback_dictionary_cache (
                    id TEXT NOT NULL DEFAULT '',
                    lemma TEXT PRIMARY KEY,
                    display_form TEXT NOT NULL,
                    primary_pos TEXT NOT NULL DEFAULT '',
                    zh_brief TEXT NOT NULL DEFAULT '',
                    definitions_json TEXT NOT NULL,
                    source TEXT NOT NULL,
                    updated_at REAL NOT NULL,
                    deleted_at REAL,
                    lang TEXT NOT NULL DEFAULT 'en'
                );
                """
            )
            let legacyMessyThinking = #"[{"pos":"","zh":"thinking | 美 ˈθɪŋkɪŋ | a. 思想的；有理性的 ▸ Any thinking person would not have accepted...（舊版220字截斷亂字）","en":""}]"#
            let legacyMessyCritical = #"[{"pos":"名","zh":"critical | 美 ˈkrɪtɪkḷ | 舊版截斷亂字…","en":""}]"#
            let legacyMessyQuiddity = #"[{"pos":"名","zh":"舊版單一字翻譯亂字","en":""}]"#
            let now = Date().timeIntervalSince1970
            try legacyDB.execute(
                """
                INSERT INTO fallback_dictionary_cache (id, lemma, display_form, primary_pos, zh_brief, definitions_json, source, updated_at)
                VALUES
                    ('old-1', 'thinking', 'thinking', '', 'thinking | 美 ˈθɪŋkɪŋ | 舊版截斷…', ?, 'apple_system_dictionary', ?),
                    ('old-2', 'critical', 'critical', '名', 'critical | 美 舊版截斷…', ?, 'apple_system_dictionary', ?),
                    ('old-3', 'quiddity', 'quiddity', '名', '舊版單一字翻譯亂字', ?, 'apple_offline_translation', ?);
                """,
                bindings: [
                    .text(legacyMessyThinking), .real(now),
                    .text(legacyMessyCritical), .real(now),
                    .text(legacyMessyQuiddity), .real(now)
                ]
            )
        }

        // 2. Reopen with current ReadingService -> schema migrates and marks pre-#20 rows as stale (format_version = 1)
        let ref = try TestFixtureBuilder.makeSampleReferenceDictionary()
        let sysDict = MockSystemDictionary(entries: [
            "thinking": "thinking | 美 ˈθɪŋkɪŋ | a. 1 思想的；有理性的 ▸ Any thinking person knows this.任何有思想的人都知道這點。 n. 1 思考；想法 同義參見thought",
            "critical": "critical | 美 ˈkrɪtɪkḷ | a. 1 批評的 n. 1 臨界值；關鍵因素"
        ])
        let translator = MockTranslator { text in
            if text == "the inherent nature or essence of someone or something" {
                return "事物固有的本質或實質"
            }
            return "繁中：\(text)"
        }
        let userDB = try UserDatabase(path: userDBPath)
        let service = ReadingService(
            userDB: userDB,
            referenceDictionary: ref,
            translator: translator,
            systemDictionary: sysDict
        )

        // Collect into vocab library so we can also verify VocabDetail detects stale cache
        _ = try service.collectActiveWord(lemma: "thinking")
        _ = try service.collectActiveWord(lemma: "quiddity")

        let staleLookup = try service.lookupWord(surfaceForm: "thinking")
        XCTAssertTrue(staleLookup.hasStaleFallbackCache)
        XCTAssertTrue(staleLookup.needsFallbackLookup)

        let staleDetail = try service.vocabDetail(lemma: "thinking")
        XCTAssertTrue(staleDetail.hasStaleFallbackCache)

        // 3. Auto-refresh unlisted word (`thinking`) via system dictionary -> replaces messy v1 cache with clean v2
        let refreshedThinking = try service.trySystemDictionaryFallback(for: "thinking")
        XCTAssertFalse(refreshedThinking.hasStaleFallbackCache)
        XCTAssertFalse(refreshedThinking.needsFallbackLookup)
        XCTAssertEqual(refreshedThinking.dictionaryEntry?.source, .appleSystemDictionary)
        XCTAssertEqual(refreshedThinking.dictionaryEntry?.definitions.map(\.pos), ["形", "名"])
        XCTAssertFalse(refreshedThinking.dictionaryEntry?.definitions[0].zh.contains("舊版220字") ?? true)
        XCTAssertFalse(refreshedThinking.dictionaryEntry?.definitions[0].zh.contains("ˈθɪŋkɪŋ") ?? true)
        XCTAssertEqual(refreshedThinking.dictionaryEntry?.examples.count, 1)

        // VocabDetail now sees clean v2 cache and no longer reports stale
        let refreshedDetail = try service.vocabDetail(lemma: "thinking")
        XCTAssertFalse(refreshedDetail.hasStaleFallbackCache)
        XCTAssertEqual(refreshedDetail.dictionaryEntry?.source, .appleSystemDictionary)
        XCTAssertEqual(refreshedDetail.dictionaryEntry?.definitions.map(\.pos), ["形", "名"])

        // Subsequent lookup hits v2 cache without re-querying system dictionary
        let queryCountAfterFirst = sysDict.queriedTerms.filter { $0 == "thinking" }.count
        XCTAssertEqual(queryCountAfterFirst, 1)
        _ = try service.trySystemDictionaryFallback(for: "thinking")
        XCTAssertEqual(sysDict.queriedTerms.filter { $0 == "thinking" }.count, 1)

        // 4. Auto-refresh partial reference word (`critical`) -> replaces stale noun fallback while preserving clean ref adj
        let refreshedCritical = try service.trySystemDictionaryFallback(for: "critical")
        XCTAssertFalse(refreshedCritical.hasStaleFallbackCache)
        let critDefs = try XCTUnwrap(refreshedCritical.dictionaryEntry?.definitions)
        XCTAssertEqual(critDefs[0].zh, "關鍵的")
        XCTAssertEqual(critDefs[1].pos, "名")
        XCTAssertTrue(critDefs[1].zh.contains("臨界值"))
        XCTAssertFalse(critDefs[1].zh.contains("舊版截斷"))

        // 5. Auto-refresh stale offline-translation word (`quiddity`) where system dictionary has no entry -> Layer 3 refreshes using EN gloss
        let staleQuiddityDetail = try service.vocabDetail(lemma: "quiddity")
        XCTAssertTrue(staleQuiddityDetail.hasStaleFallbackCache)
        let refreshedQuiddity = try await service.resolveFallbackLookup(for: "quiddity")
        XCTAssertFalse(refreshedQuiddity.hasStaleFallbackCache)
        XCTAssertEqual(refreshedQuiddity.dictionaryEntry?.source, .appleOfflineTranslation)
        XCTAssertEqual(refreshedQuiddity.dictionaryEntry?.definitions.first?.zh, "事物固有的本質或實質")
        XCTAssertEqual(translator.receivedTexts, ["the inherent nature or essence of someone or something"])
        let refreshedQuiddityDetail = try service.vocabDetail(lemma: "quiddity")
        XCTAssertFalse(refreshedQuiddityDetail.hasStaleFallbackCache)
        XCTAssertEqual(refreshedQuiddityDetail.dictionaryEntry?.definitions.first?.zh, "事物固有的本質或實質")

        // 6. Stale cache for a word whose offline reference entry now has complete Chinese (`adapt`) is ignored without unnecessary refresh
        _ = try service.saveFallbackLookup(
            lemma: "adapt",
            zhBrief: "舊亂字",
            definitions: [DictionaryDefinition(pos: "", zh: "舊亂字", en: "")],
            source: .appleSystemDictionary,
            formatVersion: 1
        )
        let adaptLookup = try service.lookupWord(surfaceForm: "adapt")
        XCTAssertFalse(adaptLookup.hasStaleFallbackCache)
        XCTAssertEqual(adaptLookup.dictionaryEntry?.source, .offlineReference)
        XCTAssertEqual(adaptLookup.dictionaryEntry?.zhBrief, "適應；調整")

        // 7. If stale refresh fails (both system dict miss & translator unavailable), existing cached gloss is preserved instead of wiped
        _ = try service.saveFallbackLookup(
            lemma: "ephemera",
            zhBrief: "舊版保留釋義",
            definitions: [DictionaryDefinition(pos: "", zh: "舊版保留釋義", en: "")],
            source: .appleSystemDictionary,
            formatVersion: 1
        )
        let offlineOnlyService = ReadingService(
            userDB: userDB,
            referenceDictionary: ref,
            translator: nil,
            systemDictionary: MockSystemDictionary(entries: [:])
        )
        let stillKept = try await offlineOnlyService.resolveFallbackLookup(for: "ephemera")
        XCTAssertEqual(stillKept.dictionaryEntry?.definitions.first?.zh, "舊版保留釋義")
        XCTAssertTrue(stillKept.hasStaleFallbackCache)

        // 8. Legacy inflected vocab entry (`adapted`, which resolves to `adapt`) still refreshes its exact fallback row when bypassLemmatization = true
        let inflectedSysDict = MockSystemDictionary(entries: [
            "adapted": "adapted | 美 əˈdæptɪd | a. 1 改編的；適應的"
        ])
        let inflectedService = ReadingService(
            userDB: userDB,
            referenceDictionary: ref,
            systemDictionary: inflectedSysDict
        )
        _ = try inflectedService.saveFallbackLookup(
            lemma: "adapted",
            zhBrief: "舊版變形亂字",
            definitions: [DictionaryDefinition(pos: "", zh: "舊版變形亂字", en: "")],
            source: .appleSystemDictionary,
            formatVersion: 1
        )
        _ = try inflectedService.collectActiveWord(lemma: "adapted")
        XCTAssertTrue(try inflectedService.vocabDetail(lemma: "adapted").hasStaleFallbackCache)
        let refreshedInflected = try inflectedService.trySystemDictionaryFallback(
            for: "adapted",
            bypassLemmatization: true
        )
        XCTAssertFalse(refreshedInflected.hasStaleFallbackCache)
        let refreshedInflectedDetail = try inflectedService.vocabDetail(lemma: "adapted")
        XCTAssertFalse(refreshedInflectedDetail.hasStaleFallbackCache)
        XCTAssertEqual(refreshedInflectedDetail.dictionaryEntry?.definitions.first?.zh, "改編的；適應的")
    }

    // MARK: - 13. Speech Rate & Show English Definitions Preferences (#21, #28)

    func testPreferencesSpeechRateAndShowEnglishDefinitionsPersistence() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // Default preferences: standard speech rate, English definitions hidden by default
        let defaults = try service.getPreferences()
        XCTAssertEqual(defaults.speechRate, .standard)
        XCTAssertFalse(defaults.showEnglishDefinitions)

        // Update and persist
        var updated = defaults
        updated.speechRate = .slightlyFast
        updated.showEnglishDefinitions = true
        try service.savePreferences(updated)

        let reloaded = try service.getPreferences()
        XCTAssertEqual(reloaded.speechRate, .slightlyFast)
        XCTAssertTrue(reloaded.showEnglishDefinitions)

        // Verify all 5 speech rate tiers have monotonically increasing multipliers
        let rates = SpeechRate.allCases.map(\.rateMultiplier)
        XCTAssertEqual(SpeechRate.allCases.count, 5)
        for idx in 1..<rates.count {
            XCTAssertGreaterThan(rates[idx], rates[idx - 1])
        }
    }

    // MARK: - 14. Uncollected Dictionary Search in Vocab Library (#27)

    func testSearchUncollectedDictionarySupportsLemmatizationPrefixAndUnlistedTerms() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // 1. Empty vocab library still returns dictionary candidates (prefix + exact)
        let adaptHits = try service.searchUncollectedDictionary(query: "adap")
        XCTAssertTrue(adaptHits.contains(where: { $0.lemma == "adapt" && $0.isInReferenceDictionary }))
        XCTAssertTrue(adaptHits.contains(where: { $0.lemma == "adaptation" && $0.isInReferenceDictionary }))

        // 2. Inflection query resolves to base lemma as top result
        let wentHits = try service.searchUncollectedDictionary(query: "went")
        XCTAssertEqual(wentHits.first?.lemma, "go")
        XCTAssertEqual(wentHits.first?.matchedFromSurface, "went")
        XCTAssertEqual(wentHits.first?.inflectionLabel, "過去式")
        XCTAssertTrue(wentHits.first?.isInReferenceDictionary == true)

        // 3. Inflected multi-word phrase resolves to base phrase
        let phraseHits = try service.searchUncollectedDictionary(query: "gave up")
        XCTAssertEqual(phraseHits.first?.lemma, "give up")
        XCTAssertEqual(phraseHits.first?.matchedFromSurface, "gave up")
        XCTAssertTrue(phraseHits.first?.isInReferenceDictionary == true)

        // 4. Collecting a word excludes it (and its auto-imported extended words) from uncollected results
        _ = try service.collectActiveWord(lemma: "adapt")
        let afterCollect = try service.searchUncollectedDictionary(query: "adapt")
        XCTAssertFalse(afterCollect.contains(where: { $0.lemma == "adapt" }))
        XCTAssertFalse(afterCollect.contains(where: { $0.lemma == "adaptation" }))

        // 5. Ignored words are excluded from "uncollected" dictionary search results
        _ = try service.markAsIgnored(lemma: "reshape")
        let afterIgnore = try service.searchUncollectedDictionary(query: "reshape")
        XCTAssertFalse(afterIgnore.contains(where: { $0.lemma == "reshape" }))

        // 6. Unlisted English word or multi-word phrase returns a direct lookup/collect candidate
        let unlisted = try service.searchUncollectedDictionary(query: "Large Language Model")
        XCTAssertEqual(unlisted.count, 1)
        XCTAssertEqual(unlisted[0].lemma, "large language model")
        XCTAssertEqual(unlisted[0].displayForm, "Large Language Model")
        XCTAssertFalse(unlisted[0].isInReferenceDictionary)

        // 7. Chinese-only query returns empty uncollected candidates (handled by normal vocab search)
        XCTAssertTrue(try service.searchUncollectedDictionary(query: "適應").isEmpty)
        XCTAssertTrue(try service.searchUncollectedDictionary(query: "   ").isEmpty)
    }

    // MARK: - 15. Dictionary Example Sentence Translation Cache & Resolution (#29)

    func testExampleTranslationCachingAndResolution() async throws {
        let translator = MockTranslator { text in
            switch text {
            case "New habits form slowly over time.":
                return "新习惯会随时间慢慢养成。" // Simplified to test Taiwan Traditional conversion
            case "Reading daily expands your mind.":
                return "每天閱讀能拓展你的視野。"
            default:
                return "繁中：\(text)"
            }
        }
        let service = try TestFixtureBuilder.makeInMemoryService(translator: translator)

        let examples = [
            DictionaryExample(en: "Species adapt quickly to climate shifts.", zh: "物種會迅速適應氣候變化。"),
            DictionaryExample(en: "New habits form slowly over time.", zh: ""),
            DictionaryExample(en: "Reading daily expands your mind.", zh: "")
        ]

        // Only examples without built-in Chinese are pending
        let pendingBefore = try service.pendingExampleTranslationTargets(for: examples)
        XCTAssertEqual(pendingBefore, [
            "New habits form slowly over time.",
            "Reading daily expands your mind."
        ])

        // Resolve translates only the 2 missing sentences and caches them
        let firstPass = try await service.resolveExampleTranslations(for: examples)
        XCTAssertEqual(firstPass["Species adapt quickly to climate shifts."], "物種會迅速適應氣候變化。")
        XCTAssertEqual(firstPass["New habits form slowly over time."], "新習慣會隨時間慢慢養成。")
        XCTAssertEqual(firstPass["Reading daily expands your mind."], "每天閱讀能拓展你的視野。")
        XCTAssertEqual(translator.callCount, 2)

        // Second pass hits SQLite cache with zero extra translator calls
        let pendingAfter = try service.pendingExampleTranslationTargets(for: examples)
        XCTAssertTrue(pendingAfter.isEmpty)

        let secondPass = try await service.resolveExampleTranslations(for: examples)
        XCTAssertEqual(secondPass, firstPass)
        XCTAssertEqual(translator.callCount, 2)
    }

    // MARK: - 16. SQLite Chunking & ReferenceDictionary Cache Caps (#56, #57)

    func testSQLiteChunkingHelperSplitsBatchesAndPlaceholders() {
        XCTAssertEqual(SQLiteDatabase.placeholders(count: 0), "")
        XCTAssertEqual(SQLiteDatabase.placeholders(count: 3), "?, ?, ?")

        var chunks: [([Int], String)] = []
        SQLiteDatabase.forEachChunk([1, 2, 3, 4, 5], size: 2) { slice, ph in
            chunks.append((Array(slice), ph))
        }
        XCTAssertEqual(chunks.count, 3)
        XCTAssertEqual(chunks[0].0, [1, 2])
        XCTAssertEqual(chunks[0].1, "?, ?")
        XCTAssertEqual(chunks[2].0, [5])
        XCTAssertEqual(chunks[2].1, "?")
    }

    func testReferenceDictionaryCacheCapsBoundWordFreqAndBriefCaches() throws {
        let dict = try TestFixtureBuilder.makeSampleReferenceDictionary()
        dict.maxCacheEntries = 2

        // Single-item wordFreq lookups stay bounded
        XCTAssertNotNil(dict.wordFreq(forLemma: "adapt"))
        XCTAssertNotNil(dict.wordFreq(forLemma: "reshape"))
        XCTAssertNotNil(dict.wordFreq(forLemma: "go"))
        XCTAssertLessThanOrEqual(dict.cacheCounts.wordFreq, 2)

        // Batch wordFreqs lookups evict old entries before inserting
        let freqs = dict.wordFreqs(forLemmas: ["adopt", "building"])
        XCTAssertEqual(freqs.count, 2)
        XCTAssertLessThanOrEqual(dict.cacheCounts.wordFreq, 2)

        // briefSummary hits and misses stay bounded
        XCTAssertNotNil(dict.briefSummary(forLemma: "adapt"))
        XCTAssertNotNil(dict.briefSummary(forLemma: "reshape"))
        XCTAssertNil(dict.briefSummary(forLemma: "nonexistent_word_xyz"))
        XCTAssertLessThanOrEqual(dict.cacheCounts.brief, 2)

        // entry(forLemma:) also respects briefCache & wordFreqCache bounds
        XCTAssertNotNil(dict.entry(forLemma: "go"))
        XCTAssertNotNil(dict.entry(forLemma: "adopt"))
        XCTAssertNotNil(dict.entry(forLemma: "building"))
        XCTAssertLessThanOrEqual(dict.cacheCounts.entry, 2)
        XCTAssertLessThanOrEqual(dict.cacheCounts.brief, 2)
        XCTAssertLessThanOrEqual(dict.cacheCounts.wordFreq, 2)
    }
}
