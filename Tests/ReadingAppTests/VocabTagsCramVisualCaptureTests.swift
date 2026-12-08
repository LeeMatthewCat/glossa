import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class VocabTagsCramVisualCaptureTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_765_000_000)

    func testCaptureVocabTagsCramAcrossThreeThemes() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["CAPTURE_SCREENSHOTS"] == "1",
            "Set CAPTURE_SCREENSHOTS=1 to capture @1x Vocab Tags & Cram screenshots across Paper / Light / Dark."
        )

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let outputDir = try resolveOutputDirectory()
        var savedPaths: [String] = []

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            let suffix = theme.rawValue

            // 1. Vocab Library: tag filter drawer + cram gray dot + 4-way control + neutral tag capsules
            do {
                let (appState, _, _) = try makeFixture(theme: theme)
                let view = VocabLibraryView(
                    appState: appState,
                    initialFilterDrawerOpen: true,
                    initialTagFilter: .tag(name: "期中考"),
                    referenceDate: baseNow
                )
                .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(view, name: "vocab_tags_drawer_fourway_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 2. Reader: neutral gray cram highlight (no underline) + LookupTray 4-way control & tag capsules
            do {
                let (appState, service, article) = try makeFixture(theme: theme)
                let lookup = try service.lookupWord(surfaceForm: "reshape", preferProperNoun: false)
                let readerUnit = article.focusUnits[1]
                let tokens = service.tokenize(unit: readerUnit)
                let styles = try service.highlightStyles(forTokens: tokens)

                let combined = VStack(alignment: .leading, spacing: 18) {
                    InteractiveSentenceTokensView(
                        text: readerUnit.text,
                        tokens: tokens,
                        highlightStyles: styles,
                        selectedTokenIds: [],
                        fontSize: 20,
                        fontWeight: .regular,
                        isSerif: false,
                        isFocused: true,
                        palette: appState.palette,
                        onTapWord: { _ in }
                    )
                    .padding(16)
                    .background(appState.palette.bgSurface, in: RoundedRectangle(cornerRadius: 12))

                    LookupTrayView(
                        appState: appState,
                        result: lookup,
                        history: LookupHistory(entries: [LookupItem(surfaceForm: "reshape", lemma: "reshape")]),
                        exampleTranslation: ExampleTranslationPresentation(),
                        sourceArticleId: article.id,
                        sourceFocusIndex: 1,
                        availableWidth: 960,
                        onSelectHistoryIndex: { _ in },
                        onGoBack: {},
                        onLookupChained: { _ in },
                        onRefreshLookup: { _ in },
                        onClose: {}
                    )
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(appState.palette.bgCanvas)
                .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(combined, name: "reader_cram_highlight_lookup_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 3. Batch Import Modal
            do {
                let (appState, _, _) = try makeFixture(theme: theme)
                let sheet = ZStack {
                    appState.palette.bgSidebar.ignoresSafeArea()
                    BatchImportSheetView(
                        appState: appState,
                        onOpenVocabWithTag: { _ in },
                        onStartQuickPreview: { _ in },
                        onDismiss: {}
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: appState.palette.cardShadow, radius: 20, x: 0, y: 10)
                }
                .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(sheet, name: "batch_import_modal_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 4. Quick Preview Modal
            do {
                let (appState, _, _) = try makeFixture(theme: theme)
                let batch = try XCTUnwrap(
                    appState.batchImportCramWords(rawText: "model\ngo", tagName: "單元二", now: baseNow)
                )
                appState.startQuickPreview(from: batch)
                let sheet = ZStack {
                    appState.palette.bgSidebar.ignoresSafeArea()
                    QuickPreviewSheetView(
                        appState: appState,
                        onFinish: { _ in },
                        onStartTagCram: { _ in }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: appState.palette.cardShadow, radius: 20, x: 0, y: 10)
                }
                .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(sheet, name: "quick_preview_modal_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 5. Quiz Home: Daily Review card + Tag Cram deck list with 轉入長期複習 & 開始刷題
            do {
                let (appState, _, _) = try makeFixture(theme: theme)
                appState.destination = .quiz
                let view = QuizView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(view, name: "quiz_home_tag_cram_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 6. Active Tag Cram Layout B flashcard session
            do {
                let (appState, _, _) = try makeFixture(theme: theme)
                appState.destination = .quiz
                appState.startTagCramQuiz(tagName: "期中考", now: baseNow)
                appState.revealQuizAnswer()
                let view = QuizView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(view, name: "quiz_tag_cram_active_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }
        }

        print("=== Vocab Tags & Cram @1x Visual Capture Screenshots (\(savedPaths.count) files) ===")
        for path in savedPaths {
            print("  \(path)")
        }
        XCTAssertEqual(savedPaths.count, 18)
    }

    func testCaptureQuizHomeRedesignAcrossThreeThemes() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["CAPTURE_SCREENSHOTS"] == "1",
            "Set CAPTURE_SCREENSHOTS=1 to capture @1x Quiz Home Redesign screenshots across Paper / Light / Dark."
        )

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let outputDir = try resolveOutputDirectory(subfolder: "quiz-home-redesign")
        var savedPaths: [String] = []

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            let suffix = theme.rawValue

            // 1. With tags + due active cards
            do {
                let appState = try makeQuizHomeFixture(theme: theme, withTags: true, markDailyDone: false)
                let view = QuizView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_home_with_tags_due_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 2. No tags + due active cards (dashed empty tag card + "前往單字庫")
            do {
                let appState = try makeQuizHomeFixture(theme: theme, withTags: false, markDailyDone: false)
                let view = QuizView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_home_no_tags_due_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 3. With tags + daily done ("今日待複習已完成" + "提前複習")
            do {
                let appState = try makeQuizHomeFixture(theme: theme, withTags: true, markDailyDone: true)
                let view = QuizView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_home_with_tags_done_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 4. No tags + daily done
            do {
                let appState = try makeQuizHomeFixture(theme: theme, withTags: false, markDailyDone: true)
                let view = QuizView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_home_no_tags_done_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }
        }

        print("=== Quiz Home Redesign (#54) @1x Visual Capture Screenshots (\(savedPaths.count) files) ===")
        for path in savedPaths {
            print("  \(path)")
        }
        XCTAssertEqual(savedPaths.count, 12)
    }

    private func capture<V: View>(_ view: V, name: String, to directory: URL) throws -> String {
        let width = 1200
        let height = 760
        let rect = NSRect(x: 0, y: 0, width: width, height: height)

        let hosting = NSHostingView(rootView: view.frame(width: CGFloat(width), height: CGFloat(height)))
        hosting.frame = rect

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hosting.layoutSubtreeIfNeeded()

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            XCTFail("Failed to allocate @1x NSBitmapImageRep for \(name)")
            return ""
        }
        rep.size = rect.size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Failed to encode PNG for \(name)")
            return ""
        }

        let fileURL = directory.appendingPathComponent(name)
        try pngData.write(to: fileURL, options: .atomic)
        XCTAssertGreaterThan(pngData.count, 5_000, "Screenshot \(name) should not be empty")
        window.orderOut(nil)
        return fileURL.path
    }

    private func resolveOutputDirectory(subfolder: String = "vocab-tags-cram") throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                let out = dir.appendingPathComponent(".scratch/visual-checks/\(subfolder)", isDirectory: true)
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                return out
            }
            dir = dir.deletingLastPathComponent()
        }
        let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("\(subfolder)-visual-checks", isDirectory: true)
        try FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    private func makeQuizHomeFixture(theme: AppTheme, withTags: Bool, markDailyDone: Bool) throws -> AppState {
        let (appState, service, _) = try makeFixture(theme: theme)
        // Add a second active word ("go") and extended relations for realistic scope counts
        _ = try service.collectActiveWord(lemma: "go", now: baseNow)
        if !withTags {
            try service.deleteTag(named: "期中考")
        } else {
            _ = try service.addTag("寫作常用", toLemma: "adapt", now: baseNow)
            _ = try service.addTag("寫作常用", toLemma: "go", now: baseNow)
            _ = try service.batchImportCramWords(rawText: "model\nreshape", tagName: "第一課", now: baseNow)
        }
        if markDailyDone {
            _ = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered, now: baseNow)
            _ = try service.setFamiliarity(lemma: "go", familiarity: .mastered, now: baseNow)
        }
        appState.destination = .quiz
        appState.reloadAll(now: baseNow)
        return appState
    }

    private func makeFixture(theme: AppTheme) throws -> (AppState, ReadingService, Article) {
        let userDB = try UserDatabase(path: ":memory:")
        let refDB = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try refDB.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY, ipa TEXT NOT NULL DEFAULT '', primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL, definitions_json TEXT NOT NULL, examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL, word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (form TEXT NOT NULL, lemma TEXT NOT NULL, form_label TEXT NOT NULL, PRIMARY KEY (form, lemma));
            CREATE TABLE relations (source_lemma TEXT NOT NULL, target_lemma TEXT NOT NULL, relation_type TEXT NOT NULL, rank INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (source_lemma, target_lemma, relation_type));
            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """
        )

        let entries: [(String, String, String, String, String, String, Double)] = [
            (
                "reshape", "/ˌriːˈʃeɪp/", "動", "重塑；改造",
                #"[{"pos":"動","zh":"重塑；改造","en":"shape or form differently"}]"#,
                #"[{"en":"New tools reshape how teams learn.","zh":"新工具重塑團隊學習的方式。"}]"#,
                4.8
            ),
            (
                "adapt", "/əˈdæpt/", "動", "適應；調整",
                #"[{"pos":"動","zh":"適應；調整","en":"make suitable for a new use"}]"#,
                #"[{"en":"Teams adapt quickly to exam scope.","zh":"團隊會迅速適應考試範圍。"}]"#,
                5.4
            ),
            (
                "model", "/ˈmɒd.əl/", "名", "模型；典範",
                #"[{"pos":"名","zh":"模型；典範","en":"a representation of a system"}]"#,
                #"[{"en":"A clean mental model makes recall easier.","zh":"清楚的心智模型讓回憶更容易。"}]"#,
                5.8
            ),
            (
                "go", "/ɡoʊ/", "動", "去；進行",
                #"[{"pos":"動","zh":"去；進行","en":"move from one place to another"}]"#,
                #"[{"en":"They went to the library early.","zh":"他們很早就去圖書館了。"}]"#,
                6.5
            ),
            (
                "adaptation", "/ˌæd.æpˈteɪ.ʃən/", "名", "適應；改編",
                #"[{"pos":"名","zh":"適應；改編","en":"the process of changing to suit new conditions"}]"#,
                #"[{"en":"Adaptation takes patience and practice.","zh":"適應需要耐心與練習。"}]"#,
                4.5
            ),
            (
                "adopt", "/əˈdɒpt/", "動", "採用；收養",
                #"[{"pos":"動","zh":"採用；收養","en":"choose to take up or follow"}]"#,
                #"[{"en":"Teams adopt reliable study habits.","zh":"團隊採用可靠的學習習慣。"}]"#,
                5.2
            )
        ]

        for (lemma, ipa, pos, zh, defs, exs, freq) in entries {
            try refDB.execute(
                "INSERT INTO entries VALUES (?, ?, ?, ?, ?, ?, '[]', ?);",
                bindings: [.text(lemma), .text(ipa), .text(pos), .text(zh), .text(defs), .text(exs), .real(freq)]
            )
        }
        try refDB.execute("INSERT INTO relations VALUES ('adapt', 'adaptation', 'pos_family', 1);")
        try refDB.execute("INSERT INTO relations VALUES ('adapt', 'adopt', 'confusable', 1);")

        let service = ReadingService(userDB: userDB, referenceDictionary: ReferenceDictionary(database: refDB))
        let article = try service.importArticle(
            title: "Exam Cramming vs Long-Term Memory",
            rawBody: "New habits reshape how learners adapt before exams.",
            now: baseNow.addingTimeInterval(-3600)
        )
        _ = try service.collectActiveWord(
            lemma: "adapt",
            displayForm: "adapt",
            origin: .article(articleId: article.id, focusIndex: 1),
            now: baseNow
        )
        _ = try service.batchImportCramWords(rawText: "reshape\nadapt", tagName: "期中考", now: baseNow)

        let appState = AppState(service: service)
        appState.updatePreferences { $0.theme = theme }
        appState.reloadAll(now: baseNow)
        return (appState, service, article)
    }
}
