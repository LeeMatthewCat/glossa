import XCTest
@testable import ReadingCore

final class VocabOriginAndFilterTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_765_000_000)

    private func makeService() throws -> (service: ReadingService, userDB: UserDatabase) {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try TestFixtureBuilder.makeSampleReferenceDictionary()
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)
        return (service, userDB)
    }

    // MARK: - #42 Origin Tracking, Migration & Source Grouping

    func testOriginRecordingForArticleExtendedAndManualAndPreservationOnPromotion() throws {
        let (service, _) = try makeService()
        let art = try service.importArticle(
            title: "Agent Systems",
            rawBody: "First sentence has nothing. Second sentence helps models adapt quickly. Third sentence will adapt again.",
            now: baseNow
        )

        // 1. Collect from article at focusIndex 2
        let adapt = try service.collectActiveWord(
            lemma: "adapt",
            displayForm: "adapt",
            origin: .article(articleId: art.id, focusIndex: 2),
            now: baseNow
        )
        XCTAssertEqual(adapt.originKind, .article)
        XCTAssertEqual(adapt.originArticleId, art.id)
        XCTAssertEqual(adapt.originFocusIndex, 2)

        // 2. Auto-imported extended word records .extended + originSourceLemma
        let adaptation = try XCTUnwrap(try service.vocabEntry(lemma: "adaptation", isProperNoun: false))
        XCTAssertEqual(adaptation.entryKind, .posFamily)
        XCTAssertEqual(adaptation.originKind, .extended)
        XCTAssertEqual(adaptation.originSourceLemma, "adapt")

        // Promoting extended word via quiz preserves originKind == .extended and originSourceLemma == "adapt"
        let (promoted, _) = try service.recordExtendedQuizReview(lemma: "adaptation", rating: .learning, now: baseNow)
        XCTAssertEqual(promoted.entryKind, .active)
        XCTAssertEqual(promoted.originKind, .extended)
        XCTAssertEqual(promoted.originSourceLemma, "adapt")

        // 3. Manual collection records .manual
        let manual = try service.collectActiveWord(lemma: "go", displayForm: "go", origin: .manual, now: baseNow)
        XCTAssertEqual(manual.originKind, .manual)
        XCTAssertNil(manual.originArticleId)

        // 4. VocabDetail resolves originArticleTitle and groupSourceSentences pins origin article + origin sentence
        let art2 = try service.importArticle(
            title: "Newer Article",
            rawBody: "Teams adapt fast in newer projects.",
            now: baseNow.addingTimeInterval(3600)
        )
        let detail = try service.vocabDetail(lemma: "adapt")
        XCTAssertEqual(detail.originArticleTitle, "Agent Systems")

        let groups = ReadingService.groupSourceSentences(detail.sourceSentences, entry: detail.entry)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].articleId, art.id, "Origin article must be pinned first even when a newer article exists")
        XCTAssertTrue(groups[0].isOriginArticle)
        XCTAssertEqual(groups[0].primarySentence.focusIndex, 2)
        XCTAssertTrue(groups[0].isPrimaryOriginSentence)
        XCTAssertEqual(groups[0].remainingSentences.count, 1)
        XCTAssertEqual(groups[1].articleId, art2.id)
        XCTAssertFalse(groups[1].isOriginArticle)
    }

    // MARK: - #43 / #46 3-Dimensional Filter System & Live Tab Counts

    func testThreeDimensionalVocabFiltersAndLiveTabCounts() throws {
        let (service, _) = try makeService()
        let cal = Calendar(identifier: .gregorian)
        let day = FSRSEngine.secondsPerDay

        let art1 = try service.importArticle(title: "Alpha", rawBody: "Models adapt quickly.", now: baseNow)
        let art2 = try service.importArticle(title: "Beta", rawBody: "They go home.", now: baseNow)

        // Day 0 (today): article origin (appears in art1)
        _ = try service.collectActiveWord(
            lemma: "adapt",
            origin: .article(articleId: art1.id, focusIndex: 1),
            now: baseNow
        )
        // Day 1 (yesterday): manual origin, unknown
        _ = try service.collectActiveWord(
            lemma: "nuance",
            origin: .manual,
            now: baseNow.addingTimeInterval(-1 * day)
        )
        // Day 6 (boundary of last7Days: 0..6 days ago): article origin (appears in art2), learning
        _ = try service.collectActiveWord(
            lemma: "go",
            origin: .article(articleId: art2.id, focusIndex: 1),
            now: baseNow.addingTimeInterval(-6 * day)
        )
        _ = try service.setFamiliarity(lemma: "go", familiarity: .learning, now: baseNow.addingTimeInterval(-6 * day))
        // Day 7 (boundary of olderThan7Days: >= 7 days ago): manual origin (appears in NO article), mastered
        _ = try service.collectActiveWord(
            lemma: "pragmatic",
            origin: .manual,
            now: baseNow.addingTimeInterval(-7 * day)
        )
        _ = try service.setFamiliarity(lemma: "pragmatic", familiarity: .mastered, now: baseNow.addingTimeInterval(-7 * day))

        // 1. Date filter: today (day 0 only)
        let todaySnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .today),
            now: baseNow,
            calendar: cal
        )
        XCTAssertTrue(todaySnap.items.contains { $0.lemma == "adapt" })
        XCTAssertFalse(todaySnap.items.contains { $0.lemma == "nuance" })
        XCTAssertFalse(todaySnap.items.contains { $0.lemma == "go" })
        XCTAssertFalse(todaySnap.items.contains { $0.lemma == "pragmatic" })
        XCTAssertEqual(todaySnap.counts.unknown, 1)
        XCTAssertEqual(todaySnap.counts.learning, 0)

        // 2. Date filter: yesterday (day 1 only)
        let yesterdaySnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .yesterday),
            now: baseNow,
            calendar: cal
        )
        XCTAssertEqual(yesterdaySnap.items.map(\.lemma), ["nuance"])
        XCTAssertEqual(yesterdaySnap.counts.all, 1)

        // 3. Date filter: last7Days (0..6 days ago) vs olderThan7Days (>= 7 days ago) — complementary & non-overlapping
        let last7Snap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .last7Days),
            now: baseNow,
            calendar: cal
        )
        XCTAssertTrue(last7Snap.items.contains { $0.lemma == "adapt" })
        XCTAssertTrue(last7Snap.items.contains { $0.lemma == "nuance" })
        XCTAssertTrue(last7Snap.items.contains { $0.lemma == "go" })
        XCTAssertFalse(last7Snap.items.contains { $0.lemma == "pragmatic" })

        let olderSnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(dateFilter: .olderThan7Days),
            now: baseNow,
            calendar: cal
        )
        XCTAssertEqual(olderSnap.items.map(\.lemma), ["pragmatic"])
        XCTAssertEqual(olderSnap.counts.mastered, 1)
        XCTAssertEqual(olderSnap.counts.all, 1)

        let allSnap = try service.queryVocab(filter: .all, criteria: VocabListCriteria(), now: baseNow, calendar: cal)
        XCTAssertEqual(last7Snap.counts.all + olderSnap.counts.all, allSnap.counts.all, "last7Days and olderThan7Days must partition all past/today entries without overlap")

        // 4. Date filter: custom range (swapped from/to must still work inclusively)
        let customSnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(
                dateFilter: .custom(
                    from: baseNow.addingTimeInterval(-2 * day),
                    to: baseNow.addingTimeInterval(-6 * day)
                )
            ),
            now: baseNow,
            calendar: cal
        )
        XCTAssertEqual(customSnap.items.map(\.lemma), ["go"])

        // 5. Origin filter: extended
        let extSnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(originFilter: .extended),
            now: baseNow,
            calendar: cal
        )
        XCTAssertTrue(extSnap.items.allSatisfy { $0.originKind == .extended })
        XCTAssertGreaterThan(extSnap.counts.posFamily + extSnap.counts.related, 0)
        XCTAssertEqual(extSnap.counts.unknown, 0)

        // 6. Article filter: art1 vs none
        let art1Snap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(articleFilter: .article(id: art1.id)),
            now: baseNow,
            calendar: cal
        )
        XCTAssertEqual(art1Snap.items.map(\.lemma), ["adapt"])

        let noneArtSnap = try service.queryVocab(
            filter: .all,
            criteria: VocabListCriteria(originFilter: .manual, articleFilter: .none),
            now: baseNow,
            calendar: cal
        )
        XCTAssertEqual(Set(noneArtSnap.items.map(\.lemma)), Set(["nuance", "pragmatic"]))
    }
}
