import Foundation
import XCTest
@testable import ReadingCore

final class PerformanceBenchmarkTests: XCTestCase {
    private func resolveRefDBPath() -> String? {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                let full = dir.appendingPathComponent("data/reference.sqlite").path
                if FileManager.default.fileExists(atPath: full) { return full }
                let sample = dir.appendingPathComponent("data/sample_reference.sqlite").path
                if FileManager.default.fileExists(atPath: sample) { return sample }
                return nil
            }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    private func measureMs(iterations: Int = 1, _ block: () throws -> Void) rethrows -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<iterations {
            try block()
        }
        return ((CFAbsoluteTimeGetCurrent() - start) * 1000.0) / Double(max(1, iterations))
    }

    func testCoreHotPathBenchmarks() throws {
        guard ProcessInfo.processInfo.environment["RUN_PERF_BENCHMARKS"] == "1" else {
            throw XCTSkip("Set RUN_PERF_BENCHMARKS=1 to run core performance benchmarks.")
        }

        let refPath = resolveRefDBPath()
        let tempDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("perf-bench-\(UUID().uuidString).sqlite").path
        defer {
            try? FileManager.default.removeItem(atPath: tempDB)
            try? FileManager.default.removeItem(atPath: tempDB + "-wal")
            try? FileManager.default.removeItem(atPath: tempDB + "-shm")
        }

        let service = try ReadingService(userDBPath: tempDB, referenceDBPath: refPath)

        // 1. Seed 10 articles (~120 sentences each = 1,200 sentences total)
        let templates = [
            "Modern autonomous coding agents can accelerate routine software engineering tasks while still requiring careful architectural judgment from experienced developers.",
            "When readers examine dense technical essays over many paragraphs, smooth scrolling and immediate sentence focus transitions preserve deep cognitive concentration.",
            "Researchers observed that subtle terminology shifts across consecutive sections often reveal hidden assumptions about system reliability and user workflow design.",
            "Although automated summaries compress lengthy arguments into brief bullet points, direct engagement with primary text builds durable analytical intuition.",
            "In complex interactive applications, excessive view hierarchy invalidation on the main thread causes noticeable frame drops even when processor utilization looks modest.",
            "Careful profiling separates perceived latency caused by redundant layout passes from genuine computational bottlenecks inside storage or tokenization pipelines."
        ]
        var seededArticles: [Article] = []
        for a in 0..<10 {
            var paragraphs: [String] = []
            for p in 0..<20 {
                let sentences = (0..<6).map { s in
                    "Chapter \(a + 1) section \(p * 6 + s + 1) explains how " + templates[(p + s) % templates.count]
                }
                paragraphs.append(sentences.joined(separator: " "))
            }
            let article = try service.importArticle(
                title: "Benchmark Essay #\(a + 1): Architecture and Reliability",
                rawBody: paragraphs.joined(separator: "\n\n")
            )
            seededArticles.append(article)
        }

        // 2. Seed ~300 vocab words (active + extended + cram_staged with tags)
        let seedWords = [
            "autonomous", "accelerate", "routine", "architectural", "judgment", "experienced", "developer",
            "examine", "dense", "technical", "paragraph", "smooth", "immediate", "transition", "preserve",
            "cognitive", "concentration", "researcher", "observe", "subtle", "terminology", "consecutive",
            "reveal", "assumption", "reliability", "workflow", "automated", "summary", "compress", "argument",
            "engagement", "primary", "durable", "analytical", "intuition", "complex", "interactive", "excessive",
            "hierarchy", "noticeable", "utilization", "modest", "profiling", "separate", "perceived", "latency",
            "redundant", "genuine", "computational", "bottleneck", "storage", "pipeline", "adapt", "adjust",
            "adopt", "abstract", "abundant", "accumulate", "accurate", "achieve", "acknowledge", "acquire",
            "adequate", "adjacent", "advocate", "aesthetic", "affiliate", "aggregate", "allocate", "alter",
            "ambiguous", "amend", "analogy", "analyze", "annual", "anticipate", "apparent", "append",
            "appreciate", "approach", "appropriate", "approximate", "arbitrary", "aspect", "assemble", "assess",
            "assign", "assist", "assume", "assure", "attach", "attain", "attitude", "attribute", "author",
            "authority", "available", "aware", "behalf", "benefit", "bias", "bond", "brief", "bulk", "capable",
            "capacity", "category", "cease", "challenge", "channel", "chapter", "chart", "chemical", "circumstance",
            "cite", "civil", "clarify", "classic", "clause", "code", "coherent", "coincide", "collapse",
            "colleague", "commence", "comment", "commission", "commit", "commodity", "communicate", "community",
            "compatible", "compensate", "compile", "complement", "component", "compound", "comprehensive",
            "comprise", "compute", "conceive", "concept", "conclude", "concurrent", "conduct", "confer",
            "confine", "confirm", "conflict", "conform", "consent", "consequent", "considerable", "consist",
            "constant", "constitute", "constrain", "construct", "consult", "consume", "contact", "contemporary",
            "context", "contract", "contradict", "contrary", "contrast", "contribute", "controversy", "convene",
            "converse", "convert", "convince", "cooperate", "coordinate", "core", "corporate", "correspond",
            "couple", "create", "credit", "criteria", "crucial", "culture", "currency", "cycle", "data",
            "debate", "decade", "decline", "deduce", "define", "definite", "demonstrate", "denote", "deny",
            "depress", "derive", "design", "despite", "detect", "deviate", "device", "devote", "differentiate",
            "dimension", "diminish", "discrete", "discriminate", "displace", "display", "dispose", "distinct",
            "distort", "distribute", "diverse", "document", "domain", "domestic", "dominate", "draft", "drama",
            "duration", "dynamic", "economy", "edit", "element", "eliminate", "emerge", "emphasis", "empirical",
            "enable", "encounter", "energy", "enforce", "enhance", "enormous", "ensure", "entity", "environment",
            "equate", "equip", "equivalent", "erode", "error", "establish", "estate", "estimate", "ethic",
            "ethnic", "evaluate", "eventual", "evident", "evolve", "exceed", "exclude", "exhibit", "expand",
            "expert", "explicit", "exploit", "export", "expose", "external", "extract", "facilitate", "factor"
        ]

        let now = Date()
        let pastDue = now.addingTimeInterval(-3600 * 24)
        for (idx, word) in seedWords.prefix(120).enumerated() {
            let entry = try service.collectActiveWord(
                lemma: word,
                origin: .article(articleId: seededArticles[idx % seededArticles.count].id, focusIndex: (idx % 30) + 1),
                now: pastDue
            )
            if idx % 3 == 0 {
                _ = try service.setFamiliarity(lemma: entry.lemma, familiarity: .learning, now: pastDue)
            }
            if idx % 4 == 0 {
                _ = try service.addTag("Midterm", toLemma: entry.lemma, now: pastDue)
            }
        }

        // Batch import 100 words benchmark
        let batchList = seedWords.dropFirst(120).prefix(100).enumerated()
            .map { "\($0.offset + 1). \($0.element)" }
            .joined(separator: "\n")
        let batchImportMs = try measureMs(iterations: 1) {
            _ = try service.batchImportCramWords(rawText: batchList, tagName: "ExamPrep", now: now)
        }

        // 3. Measure queryVocab (all + search + article filter)
        let queryAllMs = try measureMs(iterations: 5) {
            _ = try service.queryVocab(filter: .all, criteria: VocabListCriteria())
        }
        let querySearchMs = try measureMs(iterations: 5) {
            _ = try service.queryVocab(filter: .all, criteria: VocabListCriteria(searchQuery: "con"))
        }
        let queryArticleMs = try measureMs(iterations: 3) {
            _ = try service.queryVocab(filter: .all, criteria: VocabListCriteria(articleFilter: .article(id: seededArticles[0].id)))
        }

        // 4. Measure vocabDetail (clicking a word in VocabLibrary with 10 articles)
        let vocabDetailMs = try measureMs(iterations: 5) {
            _ = try service.vocabDetail(lemma: "reliability", isProperNoun: false)
        }

        // 5. Measure quizHomeSummary + buildQuizRound (20 cards) + buildTagCramRound (100 cards)
        let quizHomeMs = try measureMs(iterations: 5) {
            _ = try service.quizHomeSummary(scope: QuizScopeOptions(includePosFamily: true, includeRelated: true), now: now)
        }
        let buildQuizRoundMs = try measureMs(iterations: 3) {
            _ = try service.buildQuizRound(scope: QuizScopeOptions(includePosFamily: true, includeRelated: true), limit: 20, now: now)
        }
        let buildTagCramMs = try measureMs(iterations: 2) {
            _ = try service.buildTagCramRound(tagName: "ExamPrep", now: now)
        }

        // 6. Measure highlightStylesByUnit on 120-sentence article
        let targetArticle = seededArticles[0]
        var tokenGroups: [Int: [TextToken]] = [:]
        for unit in targetArticle.focusUnits {
            tokenGroups[unit.index] = service.tokenize(unit: unit)
        }
        let highlightBatchMs = try measureMs(iterations: 5) {
            _ = try service.highlightStylesByUnit(forTokenGroups: tokenGroups, showExtendedHighlights: true)
        }
        let tokenizeArticleMs = measureMs(iterations: 10) {
            for unit in targetArticle.focusUnits {
                _ = WordTokenizer.tokenize(unit.text)
            }
        }

        // 7. Measure WebArticleExtractor on large HTML with heavy <script>/<style> and nested divs
        let bigScript = String(repeating: "var x = function(a, b) { return a + b; }; /* comment */ ", count: 1500)
        var htmlParts = [
            "<!DOCTYPE html><html><head><title>Deep Perf Article</title>",
            "<style>\(String(repeating: ".cls { color: #333; margin: 4px; } ", count: 800))</style>",
            "<script>\(bigScript)</script></head><body><nav><a href='/a'>Home</a><a href='/b'>Blog</a></nav><main><article>"
        ]
        for i in 0..<80 {
            htmlParts.append("<div class='sec'><h2>Section \(i)</h2><p>Paragraph \(i) explores how autonomous systems optimize software engineering pipelines while preserving <a href='https://example.com/\(i)'>reference documentation</a> and architectural clarity across distributed modules.</p></div>")
        }
        htmlParts.append("</article></main><script>\(bigScript)</script></body></html>")
        let largeHTML = htmlParts.joined()
        let webExtractMs = try measureMs(iterations: 5) {
            _ = try WebArticleExtractor.extract(html: largeHTML, sourceURL: URL(string: "https://example.com/essay")!)
        }

        // 8. Measure SystemDictionaryParser
        let sampleDictText = """
        reliability | rɪˌlaɪəˈbɪləti |
        noun
        1. the quality of being trustworthy or of performing consistently well.
        • "the reliability of the software improved after adding automated tests."
        2. the degree to which the result of a measurement can be depended on to be accurate.
        verb (reliable)
        to depend upon consistently in engineering contexts.
        ORIGIN late 18th century: from reliable + -ity.
        """
        let sysDictParseMs = measureMs(iterations: 100) {
            _ = SystemDictionaryParser.parse(raw: sampleDictText, headword: "reliability")
        }

        print("""
        [PERF-BENCH] refDB=\(refPath != nil ? URL(fileURLWithPath: refPath!).lastPathComponent : "none")
        [PERF-BENCH] batchImport(100w)     = \(String(format: "%7.2f", batchImportMs)) ms
        [PERF-BENCH] queryVocab(all)       = \(String(format: "%7.2f", queryAllMs)) ms
        [PERF-BENCH] queryVocab(search)    = \(String(format: "%7.2f", querySearchMs)) ms
        [PERF-BENCH] queryVocab(article)   = \(String(format: "%7.2f", queryArticleMs)) ms
        [PERF-BENCH] vocabDetail(10art)    = \(String(format: "%7.2f", vocabDetailMs)) ms
        [PERF-BENCH] quizHomeSummary       = \(String(format: "%7.2f", quizHomeMs)) ms
        [PERF-BENCH] buildQuizRound(20)    = \(String(format: "%7.2f", buildQuizRoundMs)) ms
        [PERF-BENCH] buildTagCram(100)     = \(String(format: "%7.2f", buildTagCramMs)) ms
        [PERF-BENCH] highlightBatch(120s)  = \(String(format: "%7.2f", highlightBatchMs)) ms
        [PERF-BENCH] tokenize(120s)        = \(String(format: "%7.2f", tokenizeArticleMs)) ms
        [PERF-BENCH] webExtract(largeHTML) = \(String(format: "%7.2f", webExtractMs)) ms
        [PERF-BENCH] sysDictParse(1call)   = \(String(format: "%7.3f", sysDictParseMs)) ms
        """)
    }
}
