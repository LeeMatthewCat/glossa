import Foundation
import ReadingCore
@_exported import ReadingTestSupport

final class MockTranslator: SentenceTranslating, @unchecked Sendable {
    private let lock = NSLock()
    private var _callCount = 0
    private var _receivedTexts: [String] = []
    private let transform: @Sendable (String) -> String

    init(transform: @escaping @Sendable (String) -> String = { "繁中：\($0)" }) {
        self.transform = transform
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _callCount
    }

    var receivedTexts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _receivedTexts
    }

    private func record(_ text: String) {
        lock.withLock {
            _callCount += 1
            _receivedTexts.append(text)
        }
    }

    func translateToTraditionalChinese(_ text: String) async throws -> String {
        record(text)
        return transform(text)
    }
}

final class MockSpeaker: SpeechSpeaking, @unchecked Sendable {
    private let lock = NSLock()
    private var _spokenTexts: [String] = []
    private var _stopCount = 0
    private var _isSpeaking = false

    var spokenTexts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _spokenTexts
    }

    var stopCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _stopCount
    }

    var isSpeaking: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isSpeaking
    }

    func speak(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        _spokenTexts.append(text)
        _isSpeaking = true
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        _stopCount += 1
        _isSpeaking = false
    }
}

final class MockSystemDictionary: SystemDictionaryLookingUp, @unchecked Sendable {
    private let lock = NSLock()
    private let entries: [String: String]
    private var _queriedTerms: [String] = []

    init(entries: [String: String] = [:]) {
        self.entries = entries
    }

    var queriedTerms: [String] {
        lock.withLock { _queriedTerms }
    }

    func lookupDefinition(for term: String) -> String? {
        lock.withLock { _queriedTerms.append(term) }
        return entries[term.lowercased()]
    }
}

enum TestFixtureBuilder {
    static func makeSampleReferenceDictionary() throws -> ReferenceDictionary {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try db.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL DEFAULT '',
                primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL,
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL,
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL,
                PRIMARY KEY (form, lemma)
            );
            CREATE TABLE relations (
                source_lemma TEXT NOT NULL,
                target_lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                rank INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (source_lemma, target_lemma, relation_type)
            );
            CREATE TABLE metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """
        )

        struct SeedEntry {
            let lemma: String
            let ipa: String
            let pos: String
            let zh: String
            let defs: [[String: String]]
            let examples: [[String: String]]
            let inflections: [[String: String]]
            let freq: Double
        }

        let entries: [SeedEntry] = [
            SeedEntry(
                lemma: "adapt", ipa: "/əˈdæpt/", pos: "動", zh: "適應；調整",
                defs: [["pos": "動", "zh": "適應；調整", "en": "make suitable for a new use"]],
                examples: [["en": "Species adapt quickly to climate shifts.", "zh": "物種會迅速適應氣候變化。"]],
                inflections: [["label": "過去式", "form": "adapted"], ["label": "現在分詞", "form": "adapting"]],
                freq: 5.1
            ),
            SeedEntry(
                lemma: "adaptation", ipa: "/ˌæd.æpˈteɪ.ʃən/", pos: "名", zh: "適應；改編",
                defs: [["pos": "名", "zh": "適應；改編", "en": "the process of adapting"]],
                examples: [["en": "Cultural adaptation takes patience.", "zh": "文化適應需要耐心。"]],
                inflections: [["label": "複數", "form": "adaptations"]],
                freq: 4.5
            ),
            SeedEntry(
                lemma: "adaptive", ipa: "/əˈdæp.tɪv/", pos: "形", zh: "適應性的",
                defs: [["pos": "形", "zh": "適應性的", "en": "characterized by adaptation"]],
                examples: [], inflections: [], freq: 4.2
            ),
            SeedEntry(
                lemma: "adaptable", ipa: "/əˈdæp.tə.bəl/", pos: "形", zh: "能適應的",
                defs: [["pos": "形", "zh": "能適應的", "en": "able to adjust to new conditions"]],
                examples: [], inflections: [], freq: 4.0
            ),
            SeedEntry(
                lemma: "adaptability", ipa: "/əˌdæp.təˈbɪl.ə.ti/", pos: "名", zh: "適應力",
                defs: [["pos": "名", "zh": "適應力", "en": "the quality of being adaptable"]],
                examples: [], inflections: [], freq: 3.8
            ),
            SeedEntry(
                lemma: "adjust", ipa: "/əˈdʒʌst/", pos: "動", zh: "調整；校準",
                defs: [["pos": "動", "zh": "調整；校準", "en": "alter slightly"]],
                examples: [], inflections: [["label": "過去式", "form": "adjusted"]], freq: 5.0
            ),
            SeedEntry(
                lemma: "modify", ipa: "/ˈmɒd.ɪ.faɪ/", pos: "動", zh: "修改；微調",
                defs: [["pos": "動", "zh": "修改；微調", "en": "make partial changes"]],
                examples: [], inflections: [["label": "過去式", "form": "modified"]], freq: 4.8
            ),
            SeedEntry(
                lemma: "accommodate", ipa: "/əˈkɒm.ə.deɪt/", pos: "動", zh: "容納；遷就",
                defs: [["pos": "動", "zh": "容納；遷就", "en": "fit in with wishes or needs"]],
                examples: [], inflections: [], freq: 4.4
            ),
            SeedEntry(
                lemma: "tailor", ipa: "/ˈteɪ.lər/", pos: "動", zh: "量身打造",
                defs: [["pos": "動", "zh": "量身打造", "en": "adapt for a particular purpose"]],
                examples: [], inflections: [], freq: 4.1
            ),
            SeedEntry(
                lemma: "adopt", ipa: "/əˈdɒpt/", pos: "動", zh: "採用；收養",
                defs: [["pos": "動", "zh": "採用；收養", "en": "choose to take up or follow"]],
                examples: [["en": "Teams adopt new tools.", "zh": "團隊採用新工具。"]],
                inflections: [["label": "過去式", "form": "adopted"]], freq: 5.2
            ),
            SeedEntry(
                lemma: "adept", ipa: "/əˈdept/", pos: "形", zh: "熟練的",
                defs: [["pos": "形", "zh": "熟練的", "en": "very skilled or proficient"]],
                examples: [], inflections: [], freq: 3.9
            ),
            SeedEntry(
                lemma: "apart", ipa: "/əˈpɑːrt/", pos: "副", zh: "分開；相距",
                defs: [["pos": "副", "zh": "分開；相距", "en": "separated by a distance"]],
                examples: [], inflections: [], freq: 5.3
            ),
            SeedEntry(
                lemma: "apt", ipa: "/æpt/", pos: "形", zh: "恰當的；易於",
                defs: [["pos": "形", "zh": "恰當的；易於", "en": "appropriate or suitable"]],
                examples: [], inflections: [], freq: 4.0
            ),
            SeedEntry(
                lemma: "go", ipa: "/ɡoʊ/", pos: "動", zh: "去；進行",
                defs: [["pos": "動", "zh": "去；進行", "en": "move from one place to another"]],
                examples: [["en": "They went home early.", "zh": "他們很早就回家了。"]],
                inflections: [
                    ["label": "過去式", "form": "went"],
                    ["label": "過去分詞", "form": "gone"],
                    ["label": "現在分詞", "form": "going"]
                ],
                freq: 6.5
            ),
            SeedEntry(
                lemma: "reshape", ipa: "/ˌriːˈʃeɪp/", pos: "動", zh: "重塑；改造",
                defs: [["pos": "動", "zh": "重塑；改造", "en": "shape or form differently"]],
                examples: [["en": "AI reshaped modern software.", "zh": "人工智慧重塑了現代軟體。"]],
                inflections: [["label": "過去式", "form": "reshaped"], ["label": "現在分詞", "form": "reshaping"]],
                freq: 4.3
            ),
            SeedEntry(
                lemma: "transformer", ipa: "/trænsˈfɔːr.mər/", pos: "名", zh: "變壓器",
                defs: [["pos": "名", "zh": "變壓器", "en": "an apparatus for reducing or increasing voltage"]],
                examples: [["en": "The power transformer failed during the storm.", "zh": "暴風雨期間電力變壓器故障了。"]],
                inflections: [["label": "複數", "form": "transformers"]],
                freq: 4.4
            ),
            SeedEntry(
                lemma: "model", ipa: "/ˈmɒd.əl/", pos: "名", zh: "模型；典範",
                defs: [["pos": "名", "zh": "模型；典範", "en": "a representation of a system"]],
                examples: [],
                inflections: [["label": "複數", "form": "models"]],
                freq: 5.8
            ),
            SeedEntry(
                lemma: "language", ipa: "/ˈlæŋ.ɡwɪdʒ/", pos: "名", zh: "語言",
                defs: [["pos": "名", "zh": "語言", "en": "method of human communication"]],
                examples: [],
                inflections: [["label": "複數", "form": "languages"]],
                freq: 5.9
            ),
            SeedEntry(
                lemma: "quiddity", ipa: "/ˈkwɪd.ɪ.ti/", pos: "名", zh: "",
                defs: [["pos": "名", "zh": "", "en": "the inherent nature or essence of someone or something"]],
                examples: [],
                inflections: [],
                freq: 2.1
            ),
            SeedEntry(
                lemma: "give", ipa: "/ɡɪv/", pos: "動", zh: "給；給予",
                defs: [["pos": "動", "zh": "給；給予", "en": "freely transfer the possession of something"]],
                examples: [],
                inflections: [["label": "過去式", "form": "gave"], ["label": "過去分詞", "form": "given"]],
                freq: 6.2
            ),
            SeedEntry(
                lemma: "give up", ipa: "", pos: "動", zh: "放棄；戒除",
                defs: [["pos": "動", "zh": "放棄；戒除", "en": "cease making an effort; admit defeat"]],
                examples: [["en": "Never give up on reading.", "zh": "永遠不要放棄閱讀。"]],
                inflections: [],
                freq: 4.9
            ),
            SeedEntry(
                lemma: "large", ipa: "/lɑːrdʒ/", pos: "形", zh: "大的；大型的",
                defs: [["pos": "形", "zh": "大的；大型的", "en": "of considerable size"]],
                examples: [],
                inflections: [],
                freq: 5.7
            ),
            SeedEntry(
                lemma: "build", ipa: "/bɪld/", pos: "動", zh: "建造；建立",
                defs: [["pos": "動", "zh": "建造；建立", "en": "construct something by putting parts together"]],
                examples: [],
                inflections: [["label": "過去式", "form": "built"], ["label": "現在分詞", "form": "building"]],
                freq: 5.6
            ),
            SeedEntry(
                lemma: "building", ipa: "/ˈbɪld.ɪŋ/", pos: "名", zh: "建築物；建設",
                defs: [["pos": "名", "zh": "建築物；建設", "en": "a structure with a roof and walls"]],
                examples: [],
                inflections: [["label": "複數", "form": "buildings"]],
                freq: 5.5
            ),
            SeedEntry(
                lemma: "critical", ipa: "/ˈkrɪt.ɪ.kəl/", pos: "形", zh: "關鍵的",
                defs: [
                    ["pos": "形", "zh": "關鍵的", "en": "extremely important"],
                    ["pos": "名", "zh": "", "en": "a critical value or factor"]
                ],
                examples: [],
                inflections: [],
                freq: 5.4
            ),
            SeedEntry(
                lemma: "present", ipa: "/ˈprez.ənt/", pos: "名", zh: "",
                defs: [
                    ["pos": "名", "zh": "", "en": "something given as a gift"],
                    ["pos": "動", "zh": "", "en": "to introduce or show formally to an audience"]
                ],
                examples: [],
                inflections: [],
                freq: 5.3
            )
        ]

        let encoder = JSONEncoder()
        for e in entries {
            let defsJSON = String(data: try encoder.encode(e.defs), encoding: .utf8) ?? "[]"
            let exJSON = String(data: try encoder.encode(e.examples), encoding: .utf8) ?? "[]"
            let inflJSON = String(data: try encoder.encode(e.inflections), encoding: .utf8) ?? "[]"
            try db.execute(
                """
                INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                """,
                bindings: [
                    .text(e.lemma), .text(e.ipa), .text(e.pos), .text(e.zh),
                    .text(defsJSON), .text(exJSON), .text(inflJSON), .real(e.freq)
                ]
            )
        }

        let inflectionRows: [(String, String, String)] = [
            ("went", "go", "過去式"),
            ("gone", "go", "過去分詞"),
            ("going", "go", "現在分詞"),
            ("reshaped", "reshape", "過去式"),
            ("reshaping", "reshape", "現在分詞"),
            ("adapted", "adapt", "過去式"),
            ("adapting", "adapt", "現在分詞"),
            ("adopted", "adopt", "過去式"),
            ("models", "model", "複數"),
            ("transformers", "transformer", "複數"),
            ("languages", "language", "複數"),
            ("gave", "give", "過去式"),
            ("given", "give", "過去分詞"),
            ("giving", "give", "現在分詞"),
            ("built", "build", "過去式"),
            ("building", "build", "現在分詞"),
            ("buildings", "building", "複數")
        ]
        for (form, lemma, label) in inflectionRows {
            try db.execute(
                "INSERT INTO inflections (form, lemma, form_label) VALUES (?, ?, ?);",
                bindings: [.text(form), .text(lemma), .text(label)]
            )
        }

        // Seed 4 pos_family, 4 synonyms (to test cap of 3), and 4 confusables (to test cap of 3) for `adapt`.
        let relationRows: [(String, String, String, Int)] = [
            ("adapt", "adaptation", "pos_family", 1),
            ("adapt", "adaptive", "pos_family", 2),
            ("adapt", "adaptable", "pos_family", 3),
            ("adapt", "adaptability", "pos_family", 4),
            ("adapt", "adjust", "synonym", 1),
            ("adapt", "modify", "synonym", 2),
            ("adapt", "accommodate", "synonym", 3),
            ("adapt", "tailor", "synonym", 4),
            ("adapt", "adopt", "confusable", 1),
            ("adapt", "adept", "confusable", 2),
            ("adapt", "apart", "confusable", 3),
            ("adapt", "apt", "confusable", 4)
        ]
        for (src, dst, relType, rank) in relationRows {
            try db.execute(
                "INSERT INTO relations (source_lemma, target_lemma, relation_type, rank) VALUES (?, ?, ?, ?);",
                bindings: [.text(src), .text(dst), .text(relType), .int(rank)]
            )
        }

        let licensesJSON = """
        [
            {"name": "Kaikki.org (Wiktionary)", "license": "CC BY-SA 4.0", "url": "https://kaikki.org"},
            {"name": "Open English Wordnet", "license": "CC BY 4.0", "url": "https://en-word.net"}
        ]
        """
        try db.execute(
            "INSERT INTO metadata (key, value) VALUES ('licenses', ?);",
            bindings: [.text(licensesJSON)]
        )
        try db.execute(
            "INSERT INTO metadata (key, value) VALUES ('schema_version', '1');"
        )

        return ReferenceDictionary(database: db)
    }

    static func makeInMemoryService(
        translator: (any SentenceTranslating)? = nil,
        speaker: (any SpeechSpeaking)? = nil,
        systemDictionary: (any SystemDictionaryLookingUp)? = nil
    ) throws -> ReadingService {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict = try makeSampleReferenceDictionary()
        return ReadingService(
            userDB: userDB,
            referenceDictionary: refDict,
            translator: translator,
            speaker: speaker,
            systemDictionary: systemDictionary
        )
    }

    /// Builds a mock Google native `POST /v1beta/decisions` response matching every `noul` question
    /// in `request.httpBody` against `approvedTerms` (case-insensitive exact term match).
    static func googleDecisionsResponse(
        for request: URLRequest,
        approvedTerms: [String],
        totalTokens: Int = 40
    ) -> Data {
        let approvedSet = Set(approvedTerms.map { $0.lowercased() })
        guard let body = request.httpBody,
              let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let questions = root["questions"] as? [String: [String: Any]] else {
            return Data(#"{"answers":{},"usage":{"total_input_tokens":0,"total_output_tokens":0,"total_tokens":0}}"#.utf8)
        }
        var answers: [String: [String: Any]] = [:]
        for (qId, qBody) in questions {
            let instructions = qBody["instructions"] as? String ?? ""
            let matched = approvedSet.contains { term in
                instructions.lowercased().contains("\"\(term)\"")
            }
            let prob: Double = matched ? 0.99 : 0.01
            answers[qId] = [
                "type": "noul",
                "noul": prob,
                "confidence": 0.99
            ]
        }
        let payload: [String: Any] = [
            "answers": answers,
            "usage": [
                "total_input_tokens": totalTokens,
                "total_output_tokens": 0,
                "total_tokens": totalTokens
            ]
        ]
        return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
    }
}
