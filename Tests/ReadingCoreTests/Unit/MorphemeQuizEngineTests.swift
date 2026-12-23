import Foundation
import XCTest
@testable import ReadingCore

/// Phase 6-3.4 (#147): 詞素測驗引擎單元測試 — 到期複習與高頻新詞素抽考、四種範圍篩選、
/// 同類跨群組防撞題四選一、獨立詞素 FSRS 隔離、與跨午夜 +1 小時續考保護。
final class MorphemeQuizEngineTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_000_000)

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int = 0) -> Date {
        var comps = DateComponents()
        comps.calendar = utcCalendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)!
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        return comps.date!
    }

    private func locateFile(_ relativePath: String) throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(relativePath)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            dir.deleteLastPathComponent()
        }
        throw NSError(
            domain: "MorphemeQuizEngineTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate \(relativePath)"]
        )
    }

    private func makeService(
        referencePath: String = "data/sample_reference.sqlite",
        userDBPath: String = ":memory:"
    ) throws -> ReadingService {
        let refURL = try locateFile(referencePath)
        let refDict = try ReferenceDictionary(path: refURL.path)
        let userDB = try UserDatabase(path: userDBPath)
        return ReadingService(userDB: userDB, referenceDictionary: refDict)
    }

    /// Creates an in-memory Schema v2 reference DB with controlled categories, cognate families,
    /// and overlapping core-meaning tokens to test anti-collision boundaries deterministically.
    private func makeBoundaryService() throws -> ReadingService {
        let db = try SQLiteDatabase(path: ":memory:")
        try db.execute("""
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                primary_pos TEXT NOT NULL DEFAULT '',
                zh_brief TEXT NOT NULL DEFAULT '',
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE roots (
                root_id TEXT PRIMARY KEY, family_id TEXT NOT NULL, canonical_form TEXT NOT NULL,
                origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL DEFAULT '',
                all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '',
                meaning_en TEXT NOT NULL DEFAULT '', etymology_note TEXT NOT NULL DEFAULT ''
            );
            CREATE TABLE root_allomorphs (
                allomorph_id TEXT PRIMARY KEY, root_id TEXT NOT NULL, family_id TEXT NOT NULL,
                surface_form TEXT NOT NULL, is_canonical INTEGER NOT NULL DEFAULT 1, note_zh TEXT NOT NULL DEFAULT ''
            );
            CREATE TABLE affixes (
                affix_id TEXT PRIMARY KEY, kind TEXT NOT NULL, canonical_form TEXT NOT NULL,
                surface_forms_json TEXT NOT NULL DEFAULT '[]', origin TEXT NOT NULL DEFAULT '',
                core_meaning_zh TEXT NOT NULL DEFAULT '', all_meanings_zh_json TEXT NOT NULL DEFAULT '[]',
                explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '',
                categories_zh_json TEXT NOT NULL DEFAULT '[]'
            );
            CREATE TABLE word_morphemes (
                lemma TEXT PRIMARY KEY, classification TEXT NOT NULL, segments_json TEXT NOT NULL DEFAULT '[]',
                primary_root_id TEXT, primary_allomorph_id TEXT,
                root_ids_json TEXT NOT NULL DEFAULT '[]', allomorph_ids_json TEXT NOT NULL DEFAULT '[]',
                bridge_zh TEXT NOT NULL DEFAULT ''
            );
        """)

        // Words for roots & affixes
        try db.execute("""
            INSERT INTO entries VALUES
            ('impossible', 'adj.', '不可能的', 5.8),
            ('illegal', 'adj.', '非法的', 5.4),
            ('inject', 'v.', '注射', 5.0),
            ('reject', 'v.', '拒絕', 5.3),
            ('adjacent', 'adj.', '鄰近的', 4.9),
            ('jet', 'n.', '噴射機', 4.7),
            ('toss', 'v.', '拋擲', 4.6),
            ('portal', 'n.', '入口', 5.2),
            ('vision', 'n.', '視力', 5.5),
            ('audio', 'n.', '音訊', 5.1),
            ('preview', 'n.', '預覽', 4.8),
            ('cooperate', 'v.', '合作', 4.9),
            ('enable', 'v.', '使能夠', 5.0),
            ('antiwar', 'adj.', '反戰的', 4.5),
            ('subway', 'n.', '地鐵', 4.4),
            ('multiuse', 'adj.', '多用途的', 4.3),
            ('action', 'n.', '行動', 5.6),
            ('artist', 'n.', '藝術家', 5.2),
            ('active', 'adj.', '活躍的', 5.3),
            ('simplify', 'v.', '簡化', 4.9),
            ('quickly', 'adv.', '快速地', 5.4),
            ('sixteen', 'num.', '十六', 4.8);
        """)

        // Roots:
        // - f_ject family has 3 cognate variants: ject, jac, jet (core meaning "投、擲")
        // - r_toss has a DIFFERENT family but overlapping meaning token "投、拋" (must be excluded for ject!)
        // - r_port ("攜帶"), r_vis ("看"), r_aud ("聽") are clean strict distractors
        try db.execute("""
            INSERT INTO roots VALUES
            ('r_ject', 'f_ject', 'ject', 'Latin', '投、擲', '["投、擲"]', '投擲', 'throw', ''),
            ('r_toss', 'f_toss', 'ball', 'Greek', '投、拋', '["投、拋"]', '拋投', 'throw', ''),
            ('r_port', 'f_port', 'port', 'Latin', '攜帶、運送', '["攜帶、運送"]', '搬運', 'carry', ''),
            ('r_vis',  'f_vis',  'vis',  'Latin', '看、觀察', '["看、觀察"]', '視覺', 'see', ''),
            ('r_aud',  'f_aud',  'aud',  'Latin', '聽、聲音', '["聽、聲音"]', '聽覺', 'hear', '');
        """)
        try db.execute("""
            INSERT INTO root_allomorphs VALUES
            ('a_ject', 'r_ject', 'f_ject', 'ject', 1, ''),
            ('a_jac',  'r_ject', 'f_ject', 'jac',  0, ''),
            ('a_jet',  'r_ject', 'f_ject', 'jet',  0, ''),
            ('a_ball', 'r_toss', 'f_toss', 'ball', 1, ''),
            ('a_port', 'r_port', 'f_port', 'port', 1, ''),
            ('a_vis',  'r_vis',  'f_vis',  'vis',  1, ''),
            ('a_aud',  'r_aud',  'f_aud',  'aud',  1, '');
        """)

        // Prefixes:
        // - pre_in: ["否定／相反", "方向／位置"], core "否定、向內" (multi-form in-/im-/il-/ir-)
        // - pre_anti: ["否定／相反"] -> category collision with pre_in!
        // - pre_sub:  ["方向／位置"] -> category collision with pre_in!
        // - pre_pre:  ["時間／順序"], core "在……之前" -> strict cross-group
        // - pre_co:   ["共同／關係"], core "共同、一起" -> strict cross-group
        // - pre_en:   ["使動"], core "使成為" -> strict cross-group
        // - pre_multi:["程度／數量"], core "多、向內" -> meaning token collision ("向內") with pre_in!
        //
        // Suffixes:
        // - suf_tion: ["名詞"], core "行為、狀態（名詞）" (multi-form -tion/-sion)
        // - suf_ist:  ["名詞"], core "從事……的人" -> category collision with suf_tion!
        // - suf_ive:  ["形容詞"], core "傾向於……的" -> strict cross-group
        // - suf_ify:  ["動詞"], core "使成為、使……化" -> strict cross-group
        // - suf_ly:   ["副詞"], core "以……方式" -> strict cross-group
        // - suf_teen: ["數詞"], core "十幾" -> strict cross-group
        try db.execute("""
            INSERT INTO affixes VALUES
            ('pre_in',    'prefix', 'in',    '["in-","im-","il-","ir-"]', 'Latin', '否定、向內', '["否定、相反","向內"]', '', 'not; into', '["否定／相反","方向／位置"]'),
            ('pre_anti',  'prefix', 'anti',  '["anti-"]',                 'Greek', '反對、對抗', '["反對、對抗"]',       '', 'against',   '["否定／相反"]'),
            ('pre_sub',   'prefix', 'sub',   '["sub-"]',                  'Latin', '在……之下',   '["在……之下"]',         '', 'under',     '["方向／位置"]'),
            ('pre_pre',   'prefix', 'pre',   '["pre-"]',                  'Latin', '在……之前',   '["在……之前"]',         '', 'before',    '["時間／順序"]'),
            ('pre_co',    'prefix', 'co',    '["co-","com-"]',            'Latin', '共同、一起', '["共同、一起"]',       '', 'together',  '["共同／關係"]'),
            ('pre_en',    'prefix', 'en',    '["en-"]',                   'Latin', '使成為',     '["使成為"]',           '', 'cause',     '["使動"]'),
            ('pre_multi', 'prefix', 'multi', '["multi-"]',                'Latin', '多、向內',   '["多、向內"]',         '', 'many',      '["程度／數量"]'),
            ('suf_tion',  'suffix', 'tion',  '["-tion","-sion"]',         'Latin', '行為、狀態（名詞）', '["行為、狀態"]', '', 'action',  '["名詞"]'),
            ('suf_ist',   'suffix', 'ist',   '["-ist"]',                  'Greek', '從事……的人', '["從事……的人"]',       '', 'person',    '["名詞"]'),
            ('suf_ive',   'suffix', 'ive',   '["-ive"]',                  'Latin', '傾向於……的', '["傾向於……的"]',       '', 'tending',   '["形容詞"]'),
            ('suf_ify',   'suffix', 'ify',   '["-ify"]',                  'Latin', '使成為、使……化', '["使成為"]',       '', 'make',      '["動詞"]'),
            ('suf_ly',    'suffix', 'ly',    '["-ly"]',                   'Old English', '以……方式', '["以……方式"]',    '', 'manner',    '["副詞"]'),
            ('suf_teen',  'suffix', 'teen',  '["-teen"]',                 'Old English', '十幾', '["十幾"]',             '', 'ten',       '["數詞"]');
        """)

        try db.execute("""
            INSERT INTO word_morphemes VALUES
            ('impossible', 'decomposable', '[{"kind":"prefix","morpheme_id":"pre_in","surface":"im-","meaning_zh":"否定"}]', NULL, NULL, '[]', '[]', ''),
            ('illegal',    'decomposable', '[{"kind":"prefix","morpheme_id":"pre_in","surface":"il-","meaning_zh":"否定"}]', NULL, NULL, '[]', '[]', ''),
            ('inject',     'decomposable', '[{"kind":"prefix","morpheme_id":"pre_in","surface":"in-","meaning_zh":"向內"},{"kind":"root","morpheme_id":"r_ject","allomorph_id":"a_ject","surface":"ject","meaning_zh":"投"}]', 'r_ject', 'a_ject', '["r_ject"]', '["a_ject"]', ''),
            ('reject',     'decomposable', '[{"kind":"root","morpheme_id":"r_ject","allomorph_id":"a_ject","surface":"ject","meaning_zh":"投"}]', 'r_ject', 'a_ject', '["r_ject"]', '["a_ject"]', ''),
            ('adjacent',   'decomposable', '[{"kind":"root","morpheme_id":"r_ject","allomorph_id":"a_jac","surface":"jac","meaning_zh":"投"}]', 'r_ject', 'a_jac', '["r_ject"]', '["a_jac"]', ''),
            ('jet',        'free_root',    '[{"kind":"root","morpheme_id":"r_ject","allomorph_id":"a_jet","surface":"jet","meaning_zh":"投"}]', 'r_ject', 'a_jet', '["r_ject"]', '["a_jet"]', ''),
            ('toss',       'decomposable', '[{"kind":"root","morpheme_id":"r_toss","allomorph_id":"a_ball","surface":"ball","meaning_zh":"拋"}]', 'r_toss', 'a_ball', '["r_toss"]', '["a_ball"]', ''),
            ('portal',     'decomposable', '[{"kind":"root","morpheme_id":"r_port","allomorph_id":"a_port","surface":"port","meaning_zh":"攜帶"}]', 'r_port', 'a_port', '["r_port"]', '["a_port"]', ''),
            ('vision',     'decomposable', '[{"kind":"root","morpheme_id":"r_vis","allomorph_id":"a_vis","surface":"vis","meaning_zh":"看"}]', 'r_vis', 'a_vis', '["r_vis"]', '["a_vis"]', ''),
            ('audio',      'decomposable', '[{"kind":"root","morpheme_id":"r_aud","allomorph_id":"a_aud","surface":"aud","meaning_zh":"聽"}]', 'r_aud', 'a_aud', '["r_aud"]', '["a_aud"]', ''),
            ('preview',    'decomposable', '[{"kind":"prefix","morpheme_id":"pre_pre","surface":"pre-","meaning_zh":"之前"}]', NULL, NULL, '[]', '[]', ''),
            ('cooperate',  'decomposable', '[{"kind":"prefix","morpheme_id":"pre_co","surface":"co-","meaning_zh":"共同"}]', NULL, NULL, '[]', '[]', ''),
            ('enable',     'decomposable', '[{"kind":"prefix","morpheme_id":"pre_en","surface":"en-","meaning_zh":"使成為"}]', NULL, NULL, '[]', '[]', ''),
            ('antiwar',    'decomposable', '[{"kind":"prefix","morpheme_id":"pre_anti","surface":"anti-","meaning_zh":"反對"}]', NULL, NULL, '[]', '[]', ''),
            ('subway',     'decomposable', '[{"kind":"prefix","morpheme_id":"pre_sub","surface":"sub-","meaning_zh":"下方"}]', NULL, NULL, '[]', '[]', ''),
            ('multiuse',   'decomposable', '[{"kind":"prefix","morpheme_id":"pre_multi","surface":"multi-","meaning_zh":"多"}]', NULL, NULL, '[]', '[]', ''),
            ('action',     'decomposable', '[{"kind":"suffix","morpheme_id":"suf_tion","surface":"-tion","meaning_zh":"名詞"}]', NULL, NULL, '[]', '[]', ''),
            ('artist',     'decomposable', '[{"kind":"suffix","morpheme_id":"suf_ist","surface":"-ist","meaning_zh":"人"}]', NULL, NULL, '[]', '[]', ''),
            ('active',     'decomposable', '[{"kind":"suffix","morpheme_id":"suf_ive","surface":"-ive","meaning_zh":"形容詞"}]', NULL, NULL, '[]', '[]', ''),
            ('simplify',   'decomposable', '[{"kind":"suffix","morpheme_id":"suf_ify","surface":"-ify","meaning_zh":"動詞"}]', NULL, NULL, '[]', '[]', ''),
            ('quickly',    'decomposable', '[{"kind":"suffix","morpheme_id":"suf_ly","surface":"-ly","meaning_zh":"副詞"}]', NULL, NULL, '[]', '[]', ''),
            ('sixteen',    'decomposable', '[{"kind":"suffix","morpheme_id":"suf_teen","surface":"-teen","meaning_zh":"數詞"}]', NULL, NULL, '[]', '[]', '');
        """)

        return ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: ReferenceDictionary(database: db)
        )
    }

    private func assertValidFourChoiceQuestion(_ question: MorphemeQuizQuestion, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(question.options.count, 4, "Question \(question.id) must have exactly 4 options", file: file, line: line)
        XCTAssertTrue(question.options.indices.contains(question.correctIndex), file: file, line: line)
        XCTAssertTrue(question.options[question.correctIndex].isCorrect, file: file, line: line)
        XCTAssertEqual(question.options.filter(\.isCorrect).count, 1, "Question \(question.id) must have exactly 1 correct option", file: file, line: line)
        XCTAssertEqual(Set(question.options.map(\.text)).count, 4, "Option texts must be unique for \(question.id)", file: file, line: line)
        XCTAssertEqual(Set(question.options.map(\.sourceMorphemeId)).count, 4, "Source morpheme IDs must be unique for \(question.id)", file: file, line: line)
        XCTAssertEqual(Set(question.options.map(\.id)).count, 4, "Option IDs must be unique for \(question.id)", file: file, line: line)
        XCTAssertEqual(question.options[question.correctIndex].sourceMorphemeId, question.morphemeId, file: file, line: line)
    }

    // MARK: - 1. Due Review & High-Frequency New Modes + Four Scopes

    func testHighFreqNewInterleavingAndAllFourScopes() throws {
        let service = try makeService()

        // Cold-start home summary
        let initialSummary = try service.morphemeQuizHomeSummary(now: baseNow)
        XCTAssertEqual(initialSummary.dueTotalCount, 0)
        XCTAssertEqual(initialSummary.dueRootCount, 0)
        XCTAssertEqual(initialSummary.duePrefixCount, 0)
        XCTAssertEqual(initialSummary.dueSuffixCount, 0)
        XCTAssertNil(initialSummary.activeSession)
        XCTAssertEqual(initialSummary.defaultNewQuizCount, 10)

        // `.all` scope: 10 questions interleaving prefix / suffix / root
        let allPlan = try service.buildMorphemeQuizRound(
            mode: .highFreqNew,
            scope: .all,
            limit: 10,
            now: baseNow,
            seed: 42
        )
        XCTAssertEqual(allPlan.mode, .highFreqNew)
        XCTAssertEqual(allPlan.scope, .all)
        XCTAssertEqual(allPlan.questions.count, 10)
        XCTAssertEqual(allPlan.totalCount, 10)
        XCTAssertFalse(allPlan.isResumed)
        XCTAssertTrue(allPlan.questions.contains { $0.kind == .prefix }, "All scope must include prefixes")
        XCTAssertTrue(allPlan.questions.contains { $0.kind == .suffix }, "All scope must include suffixes")
        XCTAssertTrue(allPlan.questions.contains { $0.kind == .root }, "All scope must include roots")
        // Verify deterministic interleaving order (prefix, suffix, root repeating)
        XCTAssertEqual(allPlan.questions[0].kind, .prefix)
        XCTAssertEqual(allPlan.questions[1].kind, .suffix)
        XCTAssertEqual(allPlan.questions[2].kind, .root)
        for q in allPlan.questions {
            assertValidFourChoiceQuestion(q)
        }

        // Single-kind scopes
        for scope in [MorphemeQuizScope.roots, .prefixes, .suffixes] {
            let plan = try service.buildMorphemeQuizRound(
                mode: .highFreqNew,
                scope: scope,
                limit: 5,
                now: baseNow,
                seed: 77
            )
            XCTAssertFalse(plan.questions.isEmpty, "Expected questions for scope \(scope)")
            XCTAssertTrue(plan.questions.allSatisfy { scope.matches($0.kind) })
            for q in plan.questions {
                assertValidFourChoiceQuestion(q)
            }
        }
    }

    func testDueReviewOrderingByDueAtAndScopeFiltering() throws {
        let service = try makeService()
        let firstRoot = try XCTUnwrap(service.queryRootLibrary().items.first)

        // Track 4 morphemes: 3 due at distinct timestamps + 1 future (not due)
        _ = try service.setMorphemeFamiliarity(kind: .suffix, morphemeId: "suf_tion", familiarity: .unknown, now: baseNow.addingTimeInterval(-300))
        _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_in", familiarity: .unknown, now: baseNow.addingTimeInterval(-600))
        _ = try service.setMorphemeFamiliarity(kind: .root, morphemeId: firstRoot.allomorphId, familiarity: .unknown, now: baseNow.addingTimeInterval(-100))
        _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_re", familiarity: .mastered, now: baseNow)

        let summary = try service.morphemeQuizHomeSummary(now: baseNow)
        XCTAssertEqual(summary.dueTotalCount, 3)
        XCTAssertEqual(summary.duePrefixCount, 1)
        XCTAssertEqual(summary.dueSuffixCount, 1)
        XCTAssertEqual(summary.dueRootCount, 1)

        // `.dueReview` + `.all` sorted by fsrsDueAt ASC: pre_in (-600) -> suf_tion (-300) -> firstRoot (-100)
        let dueAll = try service.buildMorphemeQuizRound(mode: .dueReview, scope: .all, limit: 10, now: baseNow, seed: 11)
        XCTAssertEqual(
            dueAll.questions.map(\.identifier),
            [
                MorphemeIdentifier(kind: .prefix, morphemeId: "pre_in"),
                MorphemeIdentifier(kind: .suffix, morphemeId: "suf_tion"),
                MorphemeIdentifier(kind: .root, morphemeId: firstRoot.allomorphId)
            ]
        )

        // Scope filtering on `.dueReview`
        let duePrefixes = try service.buildMorphemeQuizRound(mode: .dueReview, scope: .prefixes, limit: 10, now: baseNow, seed: 11)
        XCTAssertEqual(duePrefixes.questions.map(\.morphemeId), ["pre_in"])

        let dueSuffixes = try service.buildMorphemeQuizRound(mode: .dueReview, scope: .suffixes, limit: 10, now: baseNow, seed: 11)
        XCTAssertEqual(dueSuffixes.questions.map(\.morphemeId), ["suf_tion"])

        let dueRoots = try service.buildMorphemeQuizRound(mode: .dueReview, scope: .roots, limit: 10, now: baseNow, seed: 11)
        XCTAssertEqual(dueRoots.questions.map(\.morphemeId), [firstRoot.allomorphId])

        // `.highFreqNew` prioritizes untracked prefixes before already-tracked ones
        let newPrefixes = try service.buildMorphemeQuizRound(mode: .highFreqNew, scope: .prefixes, limit: 3, now: baseNow, seed: 11)
        XCTAssertEqual(newPrefixes.questions.count, 3)
        XCTAssertFalse(newPrefixes.questions.contains { $0.morphemeId == "pre_in" })
        XCTAssertFalse(newPrefixes.questions.contains { $0.morphemeId == "pre_re" })
    }

    func testHighFreqNewGracefullyDegradesWhenAllMorphemesAreAlreadyTracked() throws {
        let service = try makeBoundaryService()
        // Track every active prefix in the boundary DB
        for id in ["pre_in", "pre_anti", "pre_sub", "pre_pre", "pre_co", "pre_en", "pre_multi"] {
            _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: id, familiarity: .mastered, now: baseNow)
        }

        let plan = try service.buildMorphemeQuizRound(mode: .highFreqNew, scope: .prefixes, limit: 4, now: baseNow, seed: 5)
        XCTAssertEqual(plan.questions.count, 4, "Should gracefully degrade to tracked morphemes when untracked pool is empty")
        for q in plan.questions {
            assertValidFourChoiceQuestion(q)
        }
    }

    // MARK: - 2. Cross-Group Anti-Collision Distractor Rules & Question Formatting

    func testAntiCollisionRulesOnBoundaryDataset() throws {
        let service = try makeBoundaryService()

        // Prefix: pre_in (["否定／相反", "方向／位置"], core "否定、向內")
        // Must exclude pre_anti (same category 否定／相反), pre_sub (same category 方向／位置),
        // and pre_multi (overlapping core meaning token "向內")!
        let prefixQ = try XCTUnwrap(
            service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .prefix, morphemeId: "pre_in"), seed: 101)
        )
        assertValidFourChoiceQuestion(prefixQ)
        let prefixDistractorIds = Set(prefixQ.options.filter { !$0.isCorrect }.map(\.sourceMorphemeId))
        XCTAssertEqual(prefixDistractorIds, Set(["pre_pre", "pre_co", "pre_en"]))
        XCTAssertEqual(prefixQ.variantLineZh, "拼法同化變體：in- · im- · il- · ir-")
        XCTAssertEqual(prefixQ.exampleSummaryZh, "代表例字：impossible（不可能的） · illegal（非法的） · inject（注射）")

        // Single-spelling prefix has empty variantLineZh
        let singlePrefixQ = try XCTUnwrap(
            service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .prefix, morphemeId: "pre_pre"), seed: 102)
        )
        XCTAssertEqual(singlePrefixQ.variantLineZh, "")

        // Suffix: suf_tion (["名詞"]) must exclude suf_ist (["名詞"]) and pick only from non-noun POS groups
        let suffixQ = try XCTUnwrap(
            service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .suffix, morphemeId: "suf_tion"), seed: 103)
        )
        assertValidFourChoiceQuestion(suffixQ)
        let suffixDistractorIds = Set(suffixQ.options.filter { !$0.isCorrect }.map(\.sourceMorphemeId))
        XCTAssertFalse(suffixDistractorIds.contains("suf_ist"), "Same POS category suffix must not be selected as distractor")
        XCTAssertTrue(suffixDistractorIds.isSubset(of: Set(["suf_ive", "suf_ify", "suf_ly", "suf_teen"])))
        XCTAssertEqual(suffixQ.variantLineZh, "拼法同化變體：-tion · -sion")

        // Root: a_ject (family f_ject, meaning "投、擲")
        // Must exclude same-family a_jac & a_jet AND different-family a_ball (overlapping meaning token "投")!
        let rootQ = try XCTUnwrap(
            service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .root, morphemeId: "a_ject"), seed: 104)
        )
        assertValidFourChoiceQuestion(rootQ)
        let rootDistractorIds = Set(rootQ.options.filter { !$0.isCorrect }.map(\.sourceMorphemeId))
        XCTAssertEqual(rootDistractorIds, Set(["a_port", "a_vis", "a_aud"]))
        XCTAssertEqual(rootQ.variantLineZh, "同源變體：ject · jac · jet")

        // Single-allomorph root has empty variantLineZh
        let singleRootQ = try XCTUnwrap(
            service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .root, morphemeId: "a_port"), seed: 105)
        )
        XCTAssertEqual(singleRootQ.variantLineZh, "")
    }

    func testUltraTinyDictionaryGracefullyRelaxesGroupConstraintToGuaranteeFourOptions() throws {
        // 4 prefixes ALL sharing the exact same category ["方向／位置"]
        let db = try SQLiteDatabase(path: ":memory:")
        try db.execute("""
            CREATE TABLE entries (lemma TEXT PRIMARY KEY, primary_pos TEXT NOT NULL DEFAULT '', zh_brief TEXT NOT NULL DEFAULT '', word_freq REAL NOT NULL DEFAULT 0.0);
            CREATE TABLE roots (root_id TEXT PRIMARY KEY, family_id TEXT NOT NULL, canonical_form TEXT NOT NULL, origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL DEFAULT '', all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '', etymology_note TEXT NOT NULL DEFAULT '');
            CREATE TABLE root_allomorphs (allomorph_id TEXT PRIMARY KEY, root_id TEXT NOT NULL, family_id TEXT NOT NULL, surface_form TEXT NOT NULL, is_canonical INTEGER NOT NULL DEFAULT 1, note_zh TEXT NOT NULL DEFAULT '');
            CREATE TABLE affixes (affix_id TEXT PRIMARY KEY, kind TEXT NOT NULL, canonical_form TEXT NOT NULL, surface_forms_json TEXT NOT NULL DEFAULT '[]', origin TEXT NOT NULL DEFAULT '', core_meaning_zh TEXT NOT NULL DEFAULT '', all_meanings_zh_json TEXT NOT NULL DEFAULT '[]', explanation_zh TEXT NOT NULL DEFAULT '', meaning_en TEXT NOT NULL DEFAULT '', categories_zh_json TEXT NOT NULL DEFAULT '[]');
            CREATE TABLE word_morphemes (lemma TEXT PRIMARY KEY, classification TEXT NOT NULL, segments_json TEXT NOT NULL DEFAULT '[]', primary_root_id TEXT, primary_allomorph_id TEXT, root_ids_json TEXT NOT NULL DEFAULT '[]', allomorph_ids_json TEXT NOT NULL DEFAULT '[]', bridge_zh TEXT NOT NULL DEFAULT '');
        """)
        try db.execute("""
            INSERT INTO entries VALUES ('sub1', 'n.', '下', 5.0), ('super1', 'n.', '上', 5.0), ('trans1', 'n.', '跨', 5.0), ('ex1', 'n.', '外', 5.0);
            INSERT INTO affixes VALUES
            ('p1', 'prefix', 'sub',   '["sub-"]',   'Latin', '在下方', '["在下方"]', '', 'under',  '["方向／位置"]'),
            ('p2', 'prefix', 'super', '["super-"]', 'Latin', '在上方', '["在上方"]', '', 'above',  '["方向／位置"]'),
            ('p3', 'prefix', 'trans', '["trans-"]', 'Latin', '跨越',   '["跨越"]',   '', 'across', '["方向／位置"]'),
            ('p4', 'prefix', 'ex',    '["ex-"]',    'Latin', '向外',   '["向外"]',   '', 'out',    '["方向／位置"]');
            INSERT INTO word_morphemes VALUES
            ('sub1',   'decomposable', '[{"kind":"prefix","morpheme_id":"p1","surface":"sub-","meaning_zh":"下"}]', NULL, NULL, '[]', '[]', ''),
            ('super1', 'decomposable', '[{"kind":"prefix","morpheme_id":"p2","surface":"super-","meaning_zh":"上"}]', NULL, NULL, '[]', '[]', ''),
            ('trans1', 'decomposable', '[{"kind":"prefix","morpheme_id":"p3","surface":"trans-","meaning_zh":"跨"}]', NULL, NULL, '[]', '[]', ''),
            ('ex1',    'decomposable', '[{"kind":"prefix","morpheme_id":"p4","surface":"ex-","meaning_zh":"外"}]', NULL, NULL, '[]', '[]', '');
        """)

        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: ReferenceDictionary(database: db)
        )
        let q = try XCTUnwrap(service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .prefix, morphemeId: "p1"), seed: 7))
        assertValidFourChoiceQuestion(q)
    }

    func testAntiCollisionOnFullReferenceDatabaseWhenPresent() throws {
        let refURL: URL
        do {
            refURL = try locateFile("data/reference.sqlite")
        } catch {
            return
        }
        let refDict = try ReferenceDictionary(path: refURL.path)
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"), referenceDictionary: refDict)

        // 1. Validate EVERY active prefix
        let prefixCatalog = refDict.affixLibraryCatalog(kind: .prefix)
        let prefixById = Dictionary(uniqueKeysWithValues: prefixCatalog.map { ($0.affix.affixId, $0) })
        XCTAssertGreaterThanOrEqual(prefixCatalog.count, 50)
        for (idx, entry) in prefixCatalog.enumerated() {
            let q = try XCTUnwrap(
                service.buildMorphemeQuizQuestion(
                    for: MorphemeIdentifier(kind: .prefix, morphemeId: entry.affix.affixId),
                    seed: UInt64(idx + 1)
                )
            )
            assertValidFourChoiceQuestion(q)
            let strictAvailable = prefixCatalog.filter { cand in
                cand.affix.affixId != entry.affix.affixId
                    && !MorphemeQuizDistractorPolicy.hasCategoryOverlap(entry.affix.categoriesZh, cand.affix.categoriesZh)
                    && !MorphemeQuizDistractorPolicy.hasMeaningOverlap(entry.affix.coreMeaningZh, cand.affix.coreMeaningZh)
            }
            if Set(strictAvailable.map(\.affix.coreMeaningZh)).count >= 3 {
                for opt in q.options where !opt.isCorrect {
                    let cand = try XCTUnwrap(prefixById[opt.sourceMorphemeId])
                    XCTAssertFalse(
                        MorphemeQuizDistractorPolicy.hasCategoryOverlap(entry.affix.categoriesZh, cand.affix.categoriesZh),
                        "Prefix \(entry.affix.affixId) collided category with distractor \(cand.affix.affixId)"
                    )
                    XCTAssertFalse(
                        MorphemeQuizDistractorPolicy.hasMeaningOverlap(q.coreMeaningZh, opt.text),
                        "Prefix \(entry.affix.affixId) collided meaning tokens with distractor \(cand.affix.affixId)"
                    )
                }
            }
        }

        // 2. Validate EVERY active suffix
        let suffixCatalog = refDict.affixLibraryCatalog(kind: .suffix)
        let suffixById = Dictionary(uniqueKeysWithValues: suffixCatalog.map { ($0.affix.affixId, $0) })
        XCTAssertGreaterThanOrEqual(suffixCatalog.count, 130)
        for (idx, entry) in suffixCatalog.enumerated() {
            let q = try XCTUnwrap(
                service.buildMorphemeQuizQuestion(
                    for: MorphemeIdentifier(kind: .suffix, morphemeId: entry.affix.affixId),
                    seed: UInt64(idx + 1000)
                )
            )
            assertValidFourChoiceQuestion(q)
            let strictAvailable = suffixCatalog.filter { cand in
                cand.affix.affixId != entry.affix.affixId
                    && !MorphemeQuizDistractorPolicy.hasCategoryOverlap(entry.affix.categoriesZh, cand.affix.categoriesZh)
                    && !MorphemeQuizDistractorPolicy.hasMeaningOverlap(entry.affix.coreMeaningZh, cand.affix.coreMeaningZh)
            }
            if Set(strictAvailable.map(\.affix.coreMeaningZh)).count >= 3 {
                for opt in q.options where !opt.isCorrect {
                    let cand = try XCTUnwrap(suffixById[opt.sourceMorphemeId])
                    XCTAssertFalse(
                        MorphemeQuizDistractorPolicy.hasCategoryOverlap(entry.affix.categoriesZh, cand.affix.categoriesZh),
                        "Suffix \(entry.affix.affixId) collided POS category with distractor \(cand.affix.affixId)"
                    )
                    XCTAssertFalse(
                        MorphemeQuizDistractorPolicy.hasMeaningOverlap(q.coreMeaningZh, opt.text),
                        "Suffix \(entry.affix.affixId) collided meaning tokens with distractor \(cand.affix.affixId)"
                    )
                }
            }
        }

        // 3. Validate top 60 active roots
        let rootCatalog = refDict.rootLibraryCatalog()
        let rootById = Dictionary(uniqueKeysWithValues: rootCatalog.map { ($0.allomorph.allomorphId, $0) })
        for (idx, entry) in rootCatalog.prefix(60).enumerated() {
            let q = try XCTUnwrap(
                service.buildMorphemeQuizQuestion(
                    for: MorphemeIdentifier(kind: .root, morphemeId: entry.allomorph.allomorphId),
                    seed: UInt64(idx + 5000)
                )
            )
            assertValidFourChoiceQuestion(q)
            for opt in q.options where !opt.isCorrect {
                let cand = try XCTUnwrap(rootById[opt.sourceMorphemeId])
                XCTAssertNotEqual(
                    cand.allomorph.familyId,
                    entry.allomorph.familyId,
                    "Root \(entry.allomorph.allomorphId) must not use same-family cognate \(cand.allomorph.allomorphId) as distractor"
                )
                XCTAssertFalse(
                    MorphemeQuizDistractorPolicy.hasMeaningOverlap(q.coreMeaningZh, opt.text),
                    "Root \(entry.allomorph.allomorphId) collided meaning tokens with distractor \(cand.allomorph.allomorphId)"
                )
            }
        }
    }

    // MARK: - 3. Independent Morpheme FSRS Update & Strict Isolation from Vocab / Daily Quiz

    func testAnsweringUpdatesIndependentMorphemeFSRSWithoutPollutingVocabOrDailyBadge() throws {
        let service = try makeService()
        let question = try XCTUnwrap(
            service.buildMorphemeQuizQuestion(for: MorphemeIdentifier(kind: .prefix, morphemeId: "pre_in"), seed: 21)
        )

        // Pre-condition: empty vocab, 0 daily due, empty morpheme FSRS
        XCTAssertTrue(try service.queryVocab(filter: .all).items.isEmpty)
        XCTAssertEqual(try service.quizHomeSummary(now: baseNow).totalDailyDueCount, 0)
        XCTAssertNil(try service.morphemeFSRSState(kind: .prefix, morphemeId: "pre_in"))

        // 1. First answer CORRECT -> enrolled into morpheme_fsrs_states as `.learning` with future dueAt
        let firstResult = try service.recordMorphemeQuizAnswer(
            question: question,
            selectedIndex: question.correctIndex,
            now: baseNow
        )
        XCTAssertTrue(firstResult.isCorrect)
        XCTAssertEqual(firstResult.updatedState.familiarity, .learning)
        XCTAssertEqual(firstResult.updatedState.fsrsReps, 1)
        XCTAssertEqual(firstResult.updatedState.fsrsLapses, 0)
        XCTAssertFalse(firstResult.updatedState.isDue(at: baseNow))
        XCTAssertTrue(firstResult.fsrsSummaryZh.hasPrefix("已納入詞素 FSRS：不熟 · "))
        XCTAssertTrue(firstResult.fsrsSummaryZh.hasSuffix("天後複習"))

        // 2. Second answer WRONG -> downgraded to `.unknown`, due immediately (`今日待複習`)
        let wrongIndex = (question.correctIndex + 1) % 4
        let later = baseNow.addingTimeInterval(FSRSEngine.secondsPerDay * 4)
        let secondResult = try service.recordMorphemeQuizAnswer(
            question: question,
            selectedIndex: wrongIndex,
            now: later
        )
        XCTAssertFalse(secondResult.isCorrect)
        XCTAssertEqual(secondResult.updatedState.familiarity, .unknown)
        XCTAssertEqual(secondResult.updatedState.fsrsLapses, 1)
        XCTAssertTrue(secondResult.updatedState.isDue(at: later))
        XCTAssertEqual(secondResult.fsrsSummaryZh, "已更新詞素 FSRS：不會 · 今日待複習")

        // Morpheme quiz home summary shows 1 due prefix
        let morphemeSummary = try service.morphemeQuizHomeSummary(now: later)
        XCTAssertEqual(morphemeSummary.dueTotalCount, 1)
        XCTAssertEqual(morphemeSummary.duePrefixCount, 1)

        // Strict isolation: vocab_entries, daily_quiz_review_log, and daily vocab due badge remain untouched
        XCTAssertTrue(try service.queryVocab(filter: .all).items.isEmpty)
        XCTAssertEqual(try service.quizHomeSummary(now: later).totalDailyDueCount, 0)
        XCTAssertTrue(try service.dailyReviewedLemmas(channel: .daily, now: later, calendar: utcCalendar).isEmpty)
        XCTAssertTrue(try service.dailyReviewedLemmas(channel: .rootQuiz, now: later, calendar: utcCalendar).isEmpty)
    }

    // MARK: - 4. Unfinished Session Save, Daytime Expiry, Midnight +1h Grace (`23:49 -> 00:49`) & Resume

    func testUnfinishedSessionDaytimeExpiryMidnightGraceResumeAndClear() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("morpheme-quiz-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let userDBPath = tempDir.appendingPathComponent("user.sqlite").path

        let service = try makeService(userDBPath: userDBPath)
        let cal = utcCalendar

        let initialPlan = try service.buildMorphemeQuizRound(mode: .highFreqNew, scope: .all, limit: 6, now: baseNow, seed: 88)
        XCTAssertEqual(initialPlan.questions.count, 6)
        let remaining = Array(initialPlan.questions.dropFirst(2).map(\.identifier))

        // 1. Daytime exit (14:30) -> expires at local midnight (next day 00:00), NOT midnight grace
        let exit1430 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 14, minute: 30)
        let daytimeSaved = try service.saveUnfinishedMorphemeQuizSession(
            mode: .highFreqNew,
            scope: .all,
            totalCount: 6,
            answeredCount: 2,
            correctCount: 1,
            remainingItems: remaining,
            exitedAt: exit1430,
            calendar: cal
        )
        XCTAssertEqual(daytimeSaved.expiresAt, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 0))
        XCTAssertFalse(daytimeSaved.isMidnightGrace(calendar: cal))

        // Before midnight (23:59) -> active & resumable
        let check2359 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 59)
        XCTAssertNotNil(try service.morphemeQuizHomeSummary(now: check2359).activeSession)
        // After midnight (00:01) -> expired!
        let check0001 = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 1)
        XCTAssertNil(try service.morphemeQuizHomeSummary(now: check0001).activeSession)
        XCTAssertNil(try service.resumeMorphemeQuizRound(now: check0001, seed: 99))

        // 2. Late-night exit (23:49) -> expires at 00:49 next day, midnight grace ACTIVE
        let exit2349 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 49)
        let graceSaved = try service.saveUnfinishedMorphemeQuizSession(
            mode: .highFreqNew,
            scope: .all,
            totalCount: 6,
            answeredCount: 2,
            correctCount: 2,
            remainingItems: remaining,
            exitedAt: exit2349,
            calendar: cal
        )
        XCTAssertEqual(graceSaved.expiresAt, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 49))
        XCTAssertTrue(graceSaved.isMidnightGrace(calendar: cal))
        XCTAssertEqual(graceSaved.expiryClockHHmm(calendar: cal), "00:49")

        // Reopen database from disk at 00:20 (inside grace window) -> session persists & resumes cleanly
        let reopened = try makeService(userDBPath: userDBPath)
        let check0020 = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 20)
        let summaryAt0020 = try reopened.morphemeQuizHomeSummary(now: check0020)
        let activeAt0020 = try XCTUnwrap(summaryAt0020.activeSession)
        XCTAssertTrue(activeAt0020.isMidnightGrace(calendar: cal))
        XCTAssertEqual(activeAt0020.answeredCount, 2)
        XCTAssertEqual(activeAt0020.correctCount, 2)
        XCTAssertEqual(activeAt0020.remainingItems, remaining)

        let resumedPlan = try XCTUnwrap(try reopened.resumeMorphemeQuizRound(now: check0020, seed: 123))
        XCTAssertTrue(resumedPlan.isResumed)
        XCTAssertEqual(resumedPlan.mode, .highFreqNew)
        XCTAssertEqual(resumedPlan.scope, .all)
        XCTAssertEqual(resumedPlan.totalCount, 6)
        XCTAssertEqual(resumedPlan.priorAnsweredCount, 2)
        XCTAssertEqual(resumedPlan.priorCorrectCount, 2)
        XCTAssertEqual(resumedPlan.questions.map(\.identifier), remaining)
        for q in resumedPlan.questions {
            assertValidFourChoiceQuestion(q)
        }

        // Past grace expiry (00:50) -> automatically expires and cannot be resumed
        let check0050 = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 50)
        XCTAssertNil(try reopened.morphemeQuizHomeSummary(now: check0050).activeSession)
        XCTAssertNil(try reopened.resumeMorphemeQuizRound(now: check0050, seed: 123))

        // Explicit clear removes active session immediately even before expiry
        try reopened.clearUnfinishedMorphemeQuizSession()
        XCTAssertNil(try reopened.morphemeQuizHomeSummary(now: check0020).activeSession)
        XCTAssertNil(try reopened.resumeMorphemeQuizRound(now: check0020, seed: 123))
    }
}
