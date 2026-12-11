import Foundation
import XCTest
@testable import ReadingCore

// MARK: - Database & Vocab High-Concurrency Read/Write Tests (#76)

final class DatabaseVocabConcurrencyTests: XCTestCase {

    /// 單一檔案型 WAL SQLite 資料庫在高併發下同時執行：
    /// 新增詞條（含參照辭典自動帶入延伸字）、更新熟悉度、貼上／移除詞條標籤與查詢統計，
    /// 驗證絕不出現 `database is locked`、無資料遺失且每次快照統計一致。
    func testHighConcurrencyVocabWritesFamiliarityTagsAndStatsOnFileBackedSQLite() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("db-vocab-concurrency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("user.sqlite").path
        let userDB = try UserDatabase(path: dbPath)
        let refDict = try TestFixtureBuilder.makeSampleReferenceDictionary()
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)

        // Seed shared base entries that tag & familiarity workers will hammer concurrently.
        let sharedLemmas = ["adapt", "adopt", "reshape", "build", "give", "model", "language", "transformer"]
        for lemma in sharedLemmas {
            _ = try service.collectActiveWord(lemma: lemma, displayForm: lemma)
        }
        // Seed a dedicated word per tag-toggle worker so we can assert exact final tags deterministically.
        let toggleWords = (0..<8).map { "toggleword\($0)" }
        for word in toggleWords {
            _ = try service.collectActiveWord(lemma: word, displayForm: word)
        }

        let newWordsPerWorker = 10
        let addWorkerCount = 4
        let expectedNewWords = Set((0..<addWorkerCount).flatMap { w in
            (0..<newWordsPerWorker).map { idx in "concword\(w)_\(idx)" }
        })

        try await withThrowingTaskGroup(of: Void.self) { group in
            // 1. Concurrent vocab additions (distinct lemmas + overlapping reference lemmas).
            for worker in 0..<addWorkerCount {
                group.addTask {
                    for idx in 0..<newWordsPerWorker {
                        let lemma = "concword\(worker)_\(idx)"
                        _ = try service.collectActiveWord(lemma: lemma, displayForm: lemma)
                        if idx % 3 == 0 {
                            _ = try service.collectActiveWord(lemma: "adapt", displayForm: "adapt")
                        }
                    }
                }
            }

            // 2. Concurrent familiarity transitions on shared entries.
            for worker in 0..<4 {
                group.addTask {
                    let stages: [Familiarity] = [.unknown, .learning, .mastered]
                    for round in 0..<12 {
                        let lemma = sharedLemmas[(worker + round) % sharedLemmas.count]
                        let target = stages[(worker + round) % stages.count]
                        _ = try service.setFamiliarity(lemma: lemma, familiarity: target)
                    }
                }
            }

            // 3. Concurrent tag attach / remove (including pruning empty transient tags).
            for idx in 0..<toggleWords.count {
                let word = toggleWords[idx]
                group.addTask {
                    let persistentTag = "期中考"
                    let transientTag = "暫時標籤-\(idx % 3)"
                    _ = try service.addTag(persistentTag, toLemma: word)
                    for _ in 0..<5 {
                        _ = try service.addTag(transientTag, toLemma: word)
                        _ = try service.removeTag(transientTag, fromLemma: word)
                    }
                }
            }

            // 4. Concurrent statistics & query readers verifying count invariants throughout mutations.
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<15 {
                        let counts = try service.vocabCounts()
                        let summed = counts.unknown + counts.learning + counts.mastered
                            + counts.posFamily + counts.related + counts.properNoun + counts.cramStaged
                        XCTAssertEqual(counts.all, summed, "VocabFilterCounts.all must always equal sum of buckets")
                        _ = try service.listTagsWithCounts()
                        let snapshot = try service.queryVocab(filter: .all)
                        XCTAssertGreaterThanOrEqual(snapshot.items.count, sharedLemmas.count)
                    }
                }
            }

            try await group.waitForAll()
        }

        // Verify zero data loss for all newly added active words.
        for lemma in expectedNewWords {
            let entry = try service.vocabEntry(lemma: lemma, isProperNoun: false)
            XCTAssertNotNil(entry, "Concurrently added lemma '\(lemma)' must not be lost")
            XCTAssertEqual(entry?.entryKind, .active)
        }

        // Verify all shared entries remain active and intact.
        for lemma in sharedLemmas {
            let entry = try service.vocabEntry(lemma: lemma, isProperNoun: false)
            XCTAssertEqual(entry?.entryKind, .active)
            XCTAssertNotNil(entry?.familiarity)
        }

        // Verify exact final tag state: every toggleWord still has "期中考" and none keeps transient tags.
        for word in toggleWords {
            let tags = try service.tags(forLemma: word)
            XCTAssertEqual(tags, ["期中考"], "Persistent tag must survive concurrent transient tag add/remove")
        }
        let tagSummaries = try service.listTagsWithCounts()
        let midtermSummary = try XCTUnwrap(tagSummaries.first(where: { $0.name == "期中考" }))
        XCTAssertEqual(midtermSummary.entryCount, toggleWords.count)

        // Verify final vocabCounts matches raw DB rows.
        let finalCounts = try service.vocabCounts()
        let rawEntries = try userDB.fetchAllVocabEntries(includeIgnored: false)
        XCTAssertEqual(finalCounts.all, rawEntries.count)
    }

    /// 兩條獨立的 `ReadingService` / `UserDatabase` 連線同時讀寫同一個檔案型 WAL SQLite 資料庫，
    /// 驗證跨連線併發寫入不會出現 `database is locked`（SQLITE_BUSY）或遺失任何詞條與標籤。
    func testTwoConnectionsConcurrentlyReadWriteSameWALFileWithoutDatabaseLocked() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("db-two-conn-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("shared.sqlite").path
        // Open connection 1 first so schema & WAL mode initialize cleanly.
        let serviceA = try ReadingService(userDBPath: dbPath)
        let serviceB = try ReadingService(userDBPath: dbPath)

        let wordsA = (0..<20).map { "conn_a_word_\($0)" }
        let wordsB = (0..<20).map { "conn_b_word_\($0)" }

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for (idx, word) in wordsA.enumerated() {
                    _ = try serviceA.collectActiveWord(lemma: word, displayForm: word)
                    let fam: Familiarity = idx % 2 == 0 ? .learning : .mastered
                    _ = try serviceA.setFamiliarity(lemma: word, familiarity: fam)
                    _ = try serviceA.addTag("連線共用標籤", toLemma: word)
                    _ = try serviceA.vocabCounts()
                }
            }

            group.addTask {
                for (idx, word) in wordsB.enumerated() {
                    _ = try serviceB.collectActiveWord(lemma: word, displayForm: word)
                    let fam: Familiarity = idx % 2 == 0 ? .mastered : .unknown
                    _ = try serviceB.setFamiliarity(lemma: word, familiarity: fam)
                    _ = try serviceB.addTag("連線共用標籤", toLemma: word)
                    _ = try serviceB.listTagsWithCounts()
                }
            }

            group.addTask {
                for _ in 0..<25 {
                    let counts = try serviceA.vocabCounts()
                    XCTAssertEqual(
                        counts.all,
                        counts.unknown + counts.learning + counts.mastered
                            + counts.posFamily + counts.related + counts.properNoun + counts.cramStaged
                    )
                    _ = try serviceB.queryVocab(filter: .all)
                }
            }

            try await group.waitForAll()
        }

        // Verify from a fresh third connection that all 40 words and tag links are durably persisted.
        let verifier = try ReadingService(userDBPath: dbPath)
        let finalCounts = try verifier.vocabCounts()
        XCTAssertEqual(finalCounts.all, wordsA.count + wordsB.count)

        for word in wordsA + wordsB {
            let entry = try verifier.vocabEntry(lemma: word, isProperNoun: false)
            XCTAssertNotNil(entry, "Word '\(word)' written across dual WAL connections must be persisted")
            XCTAssertEqual(try verifier.tags(forLemma: word), ["連線共用標籤"])
        }

        let tagSummaries = try verifier.listTagsWithCounts()
        let sharedTag = try XCTUnwrap(tagSummaries.first(where: { $0.name == "連線共用標籤" }))
        XCTAssertEqual(sharedTag.entryCount, wordsA.count + wordsB.count)
    }

    /// 併發批次匯入考前暫存詞條、同時將部分暫存詞轉正為主動單字與查詢標籤統計，
    /// 驗證批次交易與四態切換互撞時不會鎖死或遺失詞條。
    func testConcurrentBatchImportCramWordsStagePromotionsAndTagQueriesStayConsistent() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("db-cram-concurrency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("cram.sqlite").path
        let service = try ReadingService(userDBPath: dbPath)

        let batchGroups: [(tag: String, words: [String])] = [
            ("第一課", (0..<12).map { "lessonone\($0)" }),
            ("第二課", (0..<12).map { "lessontwo\($0)" }),
            ("考前衝刺", ["lessonone0", "lessontwo0", "cramextra1", "cramextra2", "cramextra3"])
        ]

        try await withThrowingTaskGroup(of: Void.self) { group in
            for batch in batchGroups {
                group.addTask {
                    let raw = batch.words.joined(separator: "\n")
                    _ = try service.batchImportCramWords(rawText: raw, tagName: batch.tag)
                }
            }

            group.addTask {
                for idx in 0..<6 {
                    _ = try service.setVocabStatusStage(
                        lemma: "promotedword\(idx)",
                        stage: idx % 2 == 0 ? .learning : .mastered
                    )
                }
            }

            group.addTask {
                for _ in 0..<15 {
                    _ = try service.vocabCounts()
                    _ = try service.listTagsWithCounts()
                }
            }

            try await group.waitForAll()
        }

        let allExpectedCram = Set(batchGroups.flatMap(\.words))
        for word in allExpectedCram {
            XCTAssertNotNil(try service.vocabEntry(lemma: word, isProperNoun: false), "Batch cram word '\(word)' must exist")
        }
        for idx in 0..<6 {
            let promoted = try XCTUnwrap(try service.vocabEntry(lemma: "promotedword\(idx)", isProperNoun: false))
            XCTAssertEqual(promoted.entryKind, .active)
        }

        let counts = try service.vocabCounts()
        XCTAssertEqual(counts.all, allExpectedCram.count + 6)
        let tagMap = Dictionary(uniqueKeysWithValues: try service.listTagsWithCounts().map { ($0.name, $0.entryCount) })
        XCTAssertEqual(tagMap["第一課"], 12)
        XCTAssertEqual(tagMap["第二課"], 12)
        XCTAssertEqual(tagMap["考前衝刺"], 5)
    }
}
