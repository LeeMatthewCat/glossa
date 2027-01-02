import Foundation
import XCTest
@testable import ReadingCore

final class VocabTagsAndCramTests: XCTestCase {
    // MARK: - #49: 詞條標籤資料模型、隔離、清理與左側多維篩選

    func testTagsPersistAcrossReopenAndIsolateGeneralVsProperNounAndExtendedEntries() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vocab-tags-persist-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let now = Date(timeIntervalSince1970: 1_760_000_000)
        do {
            let db = try UserDatabase(path: tempURL.path)
            let ref = try TestFixtureBuilder.makeSampleReferenceDictionary()
            let service = ReadingService(userDB: db, referenceDictionary: ref)

            // Collect `adapt` (creates active `adapt`, posFamily `adaptation`, related `adjust`)
            _ = try service.collectActiveWord(lemma: "adapt", origin: .manual, now: now)
            // Create same-spelling general + proper noun `transformer`
            _ = try service.collectActiveWord(lemma: "transformer", origin: .manual, now: now)
            _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "深度學習架構", now: now)

            // Tag active entry with multiple tags (including leading # trimming)
            let activeTags = try service.addTag("第一課", toLemma: "adapt", isProperNoun: false, now: now)
            XCTAssertEqual(activeTags, ["第一課"])
            let activeTags2 = try service.addTag(" #期中考 ", toLemma: "adapt", isProperNoun: false, now: now)
            XCTAssertEqual(Set(activeTags2), Set(["第一課", "期中考"]))

            // Tag general `transformer` vs proper noun `Transformer` independently
            _ = try service.addTag("物理名詞", toLemma: "transformer", isProperNoun: false, now: now)
            _ = try service.addTag("AI 論文", toLemma: "transformer", isProperNoun: true, now: now)

            // Tag extended entries (`posFamily` and `related`) — must NOT change kind or familiarity
            _ = try service.addTag("第一課", toLemma: "adaptation", isProperNoun: false, now: now)
            _ = try service.addTag("期中考", toLemma: "adjust", isProperNoun: false, now: now)

            let adaptationAfter = try XCTUnwrap(service.vocabEntry(lemma: "adaptation", isProperNoun: false))
            XCTAssertEqual(adaptationAfter.entryKind, .posFamily)
            XCTAssertNil(adaptationAfter.familiarity)

            let adjustAfter = try XCTUnwrap(service.vocabEntry(lemma: "adjust", isProperNoun: false))
            XCTAssertEqual(adjustAfter.entryKind, .related)
            XCTAssertNil(adjustAfter.familiarity)

            // Extended tagged entries must not enter daily due active quiz count
            let dueCount = try service.dueActiveQuizCount(now: now)
            XCTAssertEqual(dueCount, 2, "Only active `adapt` and `transformer` should be due")
        }

        // Reopen from disk to verify persistence
        do {
            let db = try UserDatabase(path: tempURL.path)
            let ref = try TestFixtureBuilder.makeSampleReferenceDictionary()
            let service = ReadingService(userDB: db, referenceDictionary: ref)

            let adaptDetail = try service.vocabDetail(lemma: "adapt", isProperNoun: false)
            XCTAssertEqual(Set(adaptDetail.tags), Set(["第一課", "期中考"]))

            let generalTransformer = try service.vocabDetail(lemma: "transformer", isProperNoun: false)
            XCTAssertEqual(generalTransformer.tags, ["物理名詞"])

            let properTransformer = try service.vocabDetail(lemma: "transformer", isProperNoun: true)
            XCTAssertEqual(properTransformer.tags, ["AI 論文"])

            let lookup = try service.lookupWord(surfaceForm: "Transformer", preferProperNoun: true)
            XCTAssertEqual(lookup.generalTags, ["物理名詞"])
            XCTAssertEqual(lookup.properNounTags, ["AI 論文"])
            XCTAssertEqual(lookup.currentTags, ["AI 論文"])

            let tags = try service.listTagsWithCounts()
            let byName = Dictionary(uniqueKeysWithValues: tags.map { ($0.name, $0.entryCount) })
            XCTAssertEqual(byName["第一課"], 2)
            XCTAssertEqual(byName["期中考"], 2)
            XCTAssertEqual(byName["物理名詞"], 1)
            XCTAssertEqual(byName["AI 論文"], 1)
        }
    }

    func testTagRenameDeleteAndAutoCleanupWhenLastEntryUnlinked() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        _ = try service.collectActiveWord(lemma: "adapt", origin: .manual, now: now)
        _ = try service.collectActiveWord(lemma: "go", origin: .manual, now: now)

        _ = try service.addTag("小考一", toLemma: "adapt", isProperNoun: false, now: now)
        _ = try service.addTag("小考一", toLemma: "go", isProperNoun: false, now: now)
        _ = try service.addTag("暫時標籤", toLemma: "go", isProperNoun: false, now: now)

        // Removing the only entry from `暫時標籤` auto-prunes the empty tag
        let remainingGoTags = try service.removeTag("暫時標籤", fromLemma: "go", isProperNoun: false, now: now)
        XCTAssertEqual(remainingGoTags, ["小考一"])
        XCTAssertFalse(try service.listTagsWithCounts().contains(where: { $0.name == "暫時標籤" }))

        // Rename `小考一` -> `第一單元`
        try service.renameTag(from: "小考一", to: "第一單元", now: now)
        XCTAssertEqual(try service.tags(forLemma: "adapt"), ["第一單元"])
        XCTAssertEqual(try service.tags(forLemma: "go"), ["第一單元"])
        XCTAssertEqual(try service.listTagsWithCounts().map(\.name), ["第一單元"])

        // Delete `第一單元` removes tag and all links
        try service.deleteTag(named: "第一單元")
        XCTAssertTrue(try service.tags(forLemma: "adapt").isEmpty)
        XCTAssertTrue(try service.tags(forLemma: "go").isEmpty)
        XCTAssertTrue(try service.listTagsWithCounts().isEmpty)

        // Deleting the last vocab entry holding a tag also auto-prunes the tag
        _ = try service.addTag("即將刪除", toLemma: "go", isProperNoun: false, now: now)
        XCTAssertEqual(try service.listTagsWithCounts().map(\.name), ["即將刪除"])
        try service.removeGeneralEntry(lemma: "go")
        XCTAssertTrue(try service.listTagsWithCounts().isEmpty)
    }

    func testQueryVocabTagFilterIntersectsWithDateOriginAndArticleFilters() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = Date(timeIntervalSince1970: 1_760_000_000)
        let tenDaysAgo = cal.date(byAdding: .day, value: -10, to: today)!

        let article = try service.importArticle(
            title: "Tech",
            rawBody: "Species adapt quickly. Teams reshape systems.",
            now: today
        )

        _ = try service.collectActiveWord(lemma: "adapt", origin: .article(articleId: article.id, focusIndex: 1), now: today)
        _ = try service.collectActiveWord(lemma: "reshape", origin: .article(articleId: article.id, focusIndex: 2), now: tenDaysAgo)
        _ = try service.collectActiveWord(lemma: "go", origin: .manual, now: today)

        _ = try service.addTag("期中考", toLemma: "adapt", isProperNoun: false, now: today)
        _ = try service.addTag("期中考", toLemma: "reshape", isProperNoun: false, now: today)
        // `go` remains untagged; `adaptation` (posFamily) remains untagged

        // Filter by tag "期中考"
        let examSnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(tagFilter: .tag(name: "期中考")),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(Set(examSnap.items.map(\.lemma)), Set(["adapt", "reshape"]))
        XCTAssertEqual(examSnap.counts.all, 2)
        XCTAssertEqual(examSnap.counts.unknown, 2)

        // Intersect tag "期中考" + date `.today` -> only `adapt`
        let examTodaySnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .today, tagFilter: .tag(name: "期中考")),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(examTodaySnap.items.map(\.lemma), ["adapt"])
        XCTAssertEqual(examTodaySnap.counts.all, 1)

        // Filter `.untagged` + origin `.manual` -> only `go`
        let untaggedManualSnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(originFilter: .manual, tagFilter: .untagged),
            now: today,
            calendar: cal
        )
        XCTAssertEqual(untaggedManualSnap.items.map(\.lemma), ["go"])
        XCTAssertEqual(untaggedManualSnap.counts.all, 1)
    }

    // MARK: - #50: 批次加入、考前暫存（中性灰）與四段狀態轉換

    func testBatchImportParsesMessyListCreatesCramStagedAndPreservesExistingActiveFSRS() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        // Pre-existing active mastered word `adapt` with a 30-day schedule
        _ = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered, origin: .manual, now: now)
        let originalAdapt = try XCTUnwrap(service.vocabEntry(lemma: "adapt"))
        let originalDue = try XCTUnwrap(originalAdapt.fsrsDueAt)
        XCTAssertEqual(originalAdapt.familiarity, .mastered)

        let rawInput = """
        1. adapt
        2. reshape, GO;
        • adapt
        (3) model
        
        - give up
        """

        let preview = try service.previewBatchImport(rawText: rawInput)
        XCTAssertEqual(preview.totalCount, 5)
        XCTAssertEqual(preview.existingCount, 1)
        XCTAssertEqual(preview.newCount, 4)
        XCTAssertEqual(preview.parsedWords.map(\.lemma), ["adapt", "reshape", "go", "model", "give up"])

        let result = try service.batchImportCramWords(rawText: rawInput, tagName: "期中考", now: now)
        XCTAssertEqual(result.tagName, "期中考")
        XCTAssertEqual(result.newEntries.count, 4)
        XCTAssertEqual(result.existingTaggedEntries.count, 1)

        // Existing active word keeps its exact familiarity and FSRS schedule, and only receives the tag
        let adaptAfter = try XCTUnwrap(service.vocabEntry(lemma: "adapt"))
        XCTAssertEqual(adaptAfter.entryKind, .active)
        XCTAssertEqual(adaptAfter.familiarity, .mastered)
        XCTAssertEqual(adaptAfter.fsrsDueAt?.timeIntervalSince1970 ?? 0, originalDue.timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(try service.tags(forLemma: "adapt"), ["期中考"])

        // New batch-imported words enter cramStaged with nil familiarity and nil FSRS due date
        let reshape = try XCTUnwrap(service.vocabEntry(lemma: "reshape"))
        XCTAssertEqual(reshape.entryKind, .cramStaged)
        XCTAssertNil(reshape.familiarity)
        XCTAssertNil(reshape.fsrsDueAt)
        XCTAssertEqual(reshape.originKind, .manual)
        XCTAssertEqual(try service.tags(forLemma: "reshape"), ["期中考"])

        // Cram-staged words do NOT inflate today's due count
        XCTAssertEqual(try service.dueActiveQuizCount(now: now), 0)

        // Reader highlight style is `.cramStaged` (neutral gray tint, no underline)
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "reshaped"), .cramStaged)

        // Vocab counts include cramStaged in `all` and `cramStaged`, not in unknown/learning/mastered
        let counts = try service.vocabCounts()
        XCTAssertEqual(counts.cramStaged, 4)
        XCTAssertEqual(counts.mastered, 1)
        XCTAssertEqual(counts.unknown, 0)
        XCTAssertGreaterThanOrEqual(counts.all, 5)
    }

    func testFourWayStatusTransitionPromotesUnknownToTomorrowAndRevertsToCramStaged() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        _ = try service.batchImportCramWords(rawText: "reshape\nmodel\ngo", tagName: "第一課", now: now)
        XCTAssertEqual(try service.dueActiveQuizCount(now: now), 0)

        // Promote `reshape` from cramStaged -> `.unknown`: schedules tomorrow (+1 day), today's due badge stays 0!
        let promotedUnknown = try service.setVocabStatusStage(lemma: "reshape", stage: .unknown, now: now)
        XCTAssertEqual(promotedUnknown.entryKind, .active)
        XCTAssertEqual(promotedUnknown.familiarity, .unknown)
        let dueUnknown = try XCTUnwrap(promotedUnknown.fsrsDueAt)
        XCTAssertEqual(dueUnknown.timeIntervalSince(now), FSRSEngine.secondsPerDay, accuracy: 1.0)
        XCTAssertEqual(try service.dueActiveQuizCount(now: now), 0)
        XCTAssertEqual(try service.tags(forLemma: "reshape"), ["第一課"])

        // Promote `model` -> `.learning` (1...3 days) and `go` -> `.mastered` (30 days)
        let promotedLearning = try service.setVocabStatusStage(lemma: "model", stage: .learning, now: now)
        XCTAssertEqual(promotedLearning.entryKind, .active)
        XCTAssertEqual(promotedLearning.familiarity, .learning)
        let dueLearning = try XCTUnwrap(promotedLearning.fsrsDueAt)
        XCTAssertGreaterThanOrEqual(dueLearning.timeIntervalSince(now), FSRSEngine.secondsPerDay - 1)
        XCTAssertLessThanOrEqual(dueLearning.timeIntervalSince(now), 3 * FSRSEngine.secondsPerDay + 1)

        let promotedMastered = try service.setVocabStatusStage(lemma: "go", stage: .mastered, now: now)
        XCTAssertEqual(promotedMastered.entryKind, .active)
        XCTAssertEqual(promotedMastered.familiarity, .mastered)
        let dueMastered = try XCTUnwrap(promotedMastered.fsrsDueAt)
        XCTAssertEqual(dueMastered.timeIntervalSince(now), 30 * FSRSEngine.secondsPerDay, accuracy: 1.0)

        // Revert `reshape` back to `.cramStaged` — clears FSRS schedule and keeps tag intact
        let reverted = try service.setVocabStatusStage(lemma: "reshape", stage: .cramStaged, now: now)
        XCTAssertEqual(reverted.entryKind, .cramStaged)
        XCTAssertNil(reverted.familiarity)
        XCTAssertNil(reverted.fsrsDueAt)
        XCTAssertEqual(try service.tags(forLemma: "reshape"), ["第一課"])
        XCTAssertEqual(try service.highlightStyle(forSurfaceForm: "reshape"), .cramStaged)
    }

    // MARK: - #52: 標籤刷題模式、FSRS 雙軌隔離與每日至多一次升級

    func testTagCramCoversAllTaggedEntriesUpdatesLastCrammedAndIsolatesCramVsActiveFSRS() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1 = Date(timeIntervalSince1970: 1_760_000_000)
        let day1Later = day1.addingTimeInterval(3600)
        let day0 = day1.addingTimeInterval(-FSRSEngine.secondsPerDay)

        // Existing due active word `adapt` (unknown, due on day0 <= day1)
        _ = try service.collectActiveWord(lemma: "adapt", origin: .manual, now: day0)
        // Existing NOT-due active word `go` (mastered, due in 30 days)
        _ = try service.setFamiliarity(lemma: "go", familiarity: .mastered, origin: .manual, now: day1)
        let goDueBefore = try XCTUnwrap(service.vocabEntry(lemma: "go")?.fsrsDueAt)

        // Batch import `adapt`, `go`, `reshape` under tag "期中考" -> `reshape` is cramStaged, `adapt` & `go` stay active
        _ = try service.batchImportCramWords(rawText: "adapt\ngo\nreshape", tagName: "期中考", now: day0)

        // Build tag cram round on day1 -> covers all 3 words and updates `lastCrammedAt`
        let cards = try service.buildTagCramRound(tagName: "期中考", now: day1)
        XCTAssertEqual(Set(cards.map(\.lemma)), Set(["adapt", "go", "reshape"]))

        let tagSummary = try XCTUnwrap(service.listTagsWithCounts().first(where: { $0.name == "期中考" }))
        XCTAssertEqual(tagSummary.lastCrammedAt?.timeIntervalSince1970 ?? 0, day1.timeIntervalSince1970, accuracy: 1.0)

        // 1. Cram-staged word (`reshape`): rate `.good` and `.again` NEVER write to FSRS
        let cramGood = try service.recordTagCramReview(lemma: "reshape", rating: .good, now: day1, calendar: cal)
        XCTAssertFalse(cramGood.didMutateFSRS)
        XCTAssertFalse(cramGood.shouldRequeueInRound)
        let reshapeAfterGood = try XCTUnwrap(service.vocabEntry(lemma: "reshape"))
        XCTAssertEqual(reshapeAfterGood.entryKind, .cramStaged)
        XCTAssertNil(reshapeAfterGood.familiarity)
        XCTAssertNil(reshapeAfterGood.fsrsDueAt)
        XCTAssertEqual(reshapeAfterGood.fsrsReps, 0)

        let cramAgain = try service.recordTagCramReview(lemma: "reshape", rating: .again, now: day1, calendar: cal)
        XCTAssertFalse(cramAgain.didMutateFSRS)
        XCTAssertTrue(cramAgain.shouldRequeueInRound)
        XCTAssertEqual(try service.vocabEntry(lemma: "reshape")?.fsrsReps, 0)

        // 2. Due active word (`adapt`): 1st `.good` today upgrades FSRS once and marks upgraded today
        let adaptFirstGood = try service.recordTagCramReview(lemma: "adapt", rating: .good, now: day1, calendar: cal)
        XCTAssertTrue(adaptFirstGood.didMutateFSRS)
        XCTAssertEqual(adaptFirstGood.entry.familiarity, .learning)
        XCTAssertEqual(adaptFirstGood.entry.fsrsReps, 1)
        let adaptDueAfterFirst = try XCTUnwrap(adaptFirstGood.entry.fsrsDueAt)
        XCTAssertGreaterThan(adaptDueAfterFirst, day1)

        // 2nd `.good` on same day (even if forced due again or second cram round): practice-only, NO second FSRS upgrade
        let adaptSecondGood = try service.recordTagCramReview(lemma: "adapt", rating: .good, now: day1Later, calendar: cal)
        XCTAssertFalse(adaptSecondGood.didMutateFSRS)
        XCTAssertEqual(adaptSecondGood.entry.familiarity, .learning)
        XCTAssertEqual(adaptSecondGood.entry.fsrsReps, 1)

        // 3. Not-due active word (`go`): `.good` is practice-only, does NOT touch FSRS
        let goGood = try service.recordTagCramReview(lemma: "go", rating: .good, now: day1, calendar: cal)
        XCTAssertFalse(goGood.didMutateFSRS)
        XCTAssertEqual(goGood.entry.fsrsDueAt?.timeIntervalSince1970 ?? 0, goDueBefore.timeIntervalSince1970, accuracy: 0.01)

        // 4. Active word (`go`) rated `.again` in tag cram: resets to `.unknown`, due tomorrow (+1d), and requeues in-round
        let goAgain = try service.recordTagCramReview(lemma: "go", rating: .again, now: day1, calendar: cal)
        XCTAssertTrue(goAgain.didMutateFSRS)
        XCTAssertTrue(goAgain.shouldRequeueInRound)
        XCTAssertEqual(goAgain.entry.familiarity, .unknown)
        XCTAssertEqual(goAgain.entry.fsrsDueAt?.timeIntervalSince(day1) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)
        // Does NOT inflate today's due count
        XCTAssertEqual(try service.dueActiveQuizCount(now: day1), 0)
    }

    // MARK: - #53: 7 天自動交棒、手動「轉入長期複習」、無標籤交棒與每日上限（0～2 題）

    func testSevenDayAutoHandoffTimerResetManualHandoffUntaggedAndTwoCardDailyCap() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        let day0 = Date(timeIntervalSince1970: 1_760_000_000)
        let day5 = day0.addingTimeInterval(5 * FSRSEngine.secondsPerDay)
        let day6 = day0.addingTimeInterval(6 * FSRSEngine.secondsPerDay)
        let day7 = day0.addingTimeInterval(7 * FSRSEngine.secondsPerDay)
        let day11 = day0.addingTimeInterval(11 * FSRSEngine.secondsPerDay)
        let day12 = day0.addingTimeInterval(12 * FSRSEngine.secondsPerDay)

        // Batch import 4 cram words under "期末考" on day0
        _ = try service.batchImportCramWords(rawText: "adapt\nreshape\nmodel\ngo", tagName: "期末考", now: day0)

        // Day 6 (< 7 days): NOT handed off yet
        XCTAssertEqual(try service.dueActiveQuizCount(now: day6), 0)
        XCTAssertTrue(try service.buildQuizRound(now: day6).isEmpty)

        // Opening tag cram on Day 5 resets the 7-day timer!
        _ = try service.buildTagCramRound(tagName: "期末考", now: day5)
        // So on Day 7 (only 2 days since Day 5) and Day 11 (6 days since Day 5): STILL NOT handed off
        XCTAssertEqual(try service.dueActiveQuizCount(now: day7), 0)
        XCTAssertEqual(try service.dueActiveQuizCount(now: day11), 0)

        // On Day 12 (7 days since Day 5): auto-handed off! Daily cap = at most 2 cards!
        XCTAssertEqual(try service.dueActiveQuizCount(now: day12), 2)
        let summary12 = try service.quizHomeSummary(now: day12)
        XCTAssertEqual(summary12.handedOffCramCount, 2)
        XCTAssertEqual(summary12.nextRoundCount, 2)

        let round12 = try service.buildQuizRound(now: day12)
        XCTAssertEqual(round12.count, 2)
        XCTAssertTrue(round12.allSatisfy { $0.entry.entryKind == .cramStaged })

        // Manual handoff test on a separate fresh tag "單元二" (3 cram words) on day12
        _ = try service.batchImportCramWords(rawText: "give\nlarge\nbuild", tagName: "單元二", now: day12)
        try service.handOffTagToLongTermReview(tagName: "單元二", now: day12)
        // Even with 7 total handed-off cram entries across two tags, daily cap stays at 2!
        XCTAssertEqual(try service.dueActiveQuizCount(now: day12), 2)
        let roundManual = try service.buildQuizRound(now: day12)
        XCTAssertEqual(roundManual.count, 2)

        // Removing all tags from a cram entry immediately makes it eligible for daily handoff
        let service2 = try TestFixtureBuilder.makeInMemoryService()
        _ = try service2.batchImportCramWords(rawText: "adapt", tagName: "單詞標籤", now: day0)
        XCTAssertEqual(try service2.dueActiveQuizCount(now: day0), 0)
        _ = try service2.removeTag("單詞標籤", fromLemma: "adapt", isProperNoun: false, now: day0)
        XCTAssertEqual(try service2.dueActiveQuizCount(now: day0), 1)
        let untaggedRound = try service2.buildQuizRound(now: day0)
        XCTAssertEqual(untaggedRound.map(\.lemma), ["adapt"])
        XCTAssertTrue(untaggedRound.first?.usesThreeKeyInitialRating ?? false)
    }

    func testLastFsrsUpgradeAtPersistsAcrossOtherWritePathsBlockingSecondSameDayTagCramUpgrade() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let day0 = Date(timeIntervalSince1970: 1_760_000_000)
        let day1 = day0.addingTimeInterval(FSRSEngine.secondsPerDay)
        let day1Later = day1.addingTimeInterval(1800)

        _ = try service.collectActiveWord(lemma: "adapt", origin: .manual, now: day0)
        _ = try service.addTag("期中考", toLemma: "adapt", isProperNoun: false, now: day0)

        // Upgrade via daily review on day1
        _ = try service.recordQuizReview(lemma: "adapt", rating: .good, failedToday: false, now: day1)
        XCTAssertNotNil(try service.vocabEntry(lemma: "adapt")?.lastFsrsUpgradeAt)

        // Even if user manually resets familiarity to `.unknown` (making it due again) on the same day,
        // `lastFsrsUpgradeAt` is preserved so Tag Cram still blocks a 2nd same-day FSRS upgrade!
        _ = try service.setFamiliarity(lemma: "adapt", familiarity: .unknown, now: day1Later)
        XCTAssertNotNil(try service.vocabEntry(lemma: "adapt")?.lastFsrsUpgradeAt)

        let cramResult = try service.recordTagCramReview(lemma: "adapt", rating: .good, now: day1Later, calendar: cal)
        XCTAssertFalse(cramResult.didMutateFSRS)
    }

    // MARK: - #220: VocabFilter.cramStaged & Bucket Sum Invariant

    func testVocabFilterCramStagedMatchesOnlyCramEntriesAndAllBucketsSumToAll() throws {
        XCTAssertEqual(VocabFilter.cramStaged.displayTitle, "考前暫存")

        let service = try TestFixtureBuilder.makeInMemoryService()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = Date(timeIntervalSince1970: 1_760_000_000)
        let tenDaysAgo = cal.date(byAdding: .day, value: -10, to: today)!

        let article = try service.importArticle(
            title: "Cram Filter Article",
            rawBody: "Species adapt quickly. Teams reshape systems and model ideas.",
            now: today
        )

        // 1. Active unknown (`adapt`), auto-creates posFamily (`adaptation`) and related (`adjust` / `adopt` per fixture)
        _ = try service.collectActiveWord(lemma: "adapt", origin: .article(articleId: article.id, focusIndex: 1), now: today)
        // 2. Active learning (`go`)
        _ = try service.setFamiliarity(lemma: "go", familiarity: .learning, origin: .manual, now: today)
        // 3. Active mastered (`large`)
        _ = try service.setFamiliarity(lemma: "large", familiarity: .mastered, origin: .manual, now: tenDaysAgo)
        // 4. Proper noun (`Transformer`)
        _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "架構", now: today)
        // 5. Ignored word (`build`)
        _ = try service.markAsIgnored(lemma: "build", now: today)
        // 6. Cram-staged entries (`reshape`, `model`)
        _ = try service.batchImportCramWords(rawText: "reshape\nmodel", tagName: "期中考", now: today)
        _ = try service.addTag("期中考", toLemma: "adapt", isProperNoun: false, now: today)
        _ = try service.addTag("期中考", toLemma: "large", isProperNoun: false, now: tenDaysAgo)

        let nonAllFilters = VocabFilter.allCases.filter { $0 != .all }

        // Global counts
        let allSnap = try service.queryVocab(filter: .all, now: today, calendar: cal)
        XCTAssertEqual(allSnap.counts.count(for: .cramStaged), allSnap.counts.cramStaged)
        XCTAssertEqual(allSnap.counts.cramStaged, 2)
        XCTAssertEqual(
            nonAllFilters.reduce(0) { $0 + allSnap.counts.count(for: $1) },
            allSnap.counts.count(for: .all),
            "Sum of all non-.all VocabFilter bucket counts must equal .all"
        )
        XCTAssertFalse(allSnap.items.contains(where: { $0.lemma == "build" }), "Ignored words must stay excluded")

        // Filter .cramStaged returns only cramStaged entries
        let cramSnap = try service.queryVocab(filter: .cramStaged, now: today, calendar: cal)
        XCTAssertEqual(Set(cramSnap.items.map(\.lemma)), Set(["reshape", "model"]))
        XCTAssertTrue(cramSnap.items.allSatisfy { $0.entryKind == .cramStaged })

        // Bucket sum invariant holds across tag / date / origin / search intersections
        let intersections: [VocabListCriteria] = [
            VocabListCriteria(tagFilter: .tag(name: "期中考")),
            VocabListCriteria(dateFilter: .today, tagFilter: .tag(name: "期中考")),
            VocabListCriteria(originFilter: .manual),
            VocabListCriteria(searchQuery: "re")
        ]
        for criteria in intersections {
            let snap = try service.queryVocab(filter: .all, criteria: criteria, now: today, calendar: cal)
            XCTAssertEqual(
                nonAllFilters.reduce(0) { $0 + snap.counts.count(for: $1) },
                snap.counts.count(for: .all),
                "Bucket sum invariant failed for criteria: \(criteria)"
            )
        }

        // Promoting `reshape` immediately moves it out of .cramStaged and into .unknown
        _ = try service.setVocabStatusStage(lemma: "reshape", stage: .unknown, now: today)
        let afterPromote = try service.queryVocab(filter: .cramStaged, now: today, calendar: cal)
        XCTAssertEqual(afterPromote.items.map(\.lemma), ["model"])
        XCTAssertEqual(afterPromote.counts.count(for: .cramStaged), 1)
        XCTAssertEqual(afterPromote.counts.count(for: .unknown), 2)

        // Reverting `reshape` immediately returns it to .cramStaged
        _ = try service.setVocabStatusStage(lemma: "reshape", stage: .cramStaged, now: today)
        let afterRevert = try service.queryVocab(filter: .cramStaged, now: today, calendar: cal)
        XCTAssertEqual(Set(afterRevert.items.map(\.lemma)), Set(["reshape", "model"]))
        XCTAssertEqual(afterRevert.counts.count(for: .cramStaged), 2)
        XCTAssertEqual(afterRevert.counts.count(for: .unknown), 1)
    }
}
