import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class Phase25VisualCaptureTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_765_000_000)

    func testCapturePhase25VisualChecks() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["CAPTURE_SCREENSHOTS"] == "1",
            "Set CAPTURE_SCREENSHOTS=1 to capture @1x Phase 2.5 UI screenshots."
        )

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let outputDir = try resolveOutputDirectory()
        var savedPaths: [String] = []

        for theme in [AppTheme.paper, AppTheme.dark] {
            let suffix = theme == .paper ? "paper" : "dark"

            // 1. Reader LookupTray with synchronized En+Zh example highlight
            do {
                let (appState, service, art1) = try makeRichFixture(theme: theme)
                let lookup = try service.lookupWord(surfaceForm: "refreshing", preferProperNoun: false)
                var exPres = ExampleTranslationPresentation()
                exPres.isExpanded = true
                exPres.translations = [
                    "Sleep refreshes the body and the mind.": "睡眠能為身心提神。",
                    "She refreshed the page.": "她重新整理了頁面。"
                ]
                let lookupView = ScrollView {
                    LookupTrayView(
                        appState: appState,
                        result: lookup,
                        history: LookupHistory(entries: [LookupItem(surfaceForm: "refreshing", lemma: "refresh")]),
                        exampleTranslation: exPres,
                        sourceArticleId: art1.id,
                        sourceFocusIndex: 1,
                        availableWidth: 960,
                        onSelectHistoryIndex: { _ in },
                        onGoBack: {},
                        onLookupChained: { _ in },
                        onRefreshLookup: { _ in },
                        onClose: {}
                    )
                    .padding(32)
                }
                .background(appState.palette.bgCanvas)
                .preferredColorScheme(appState.palette.colorScheme)

                let path = try capture(lookupView, name: "reader_lookup_highlight_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 2. Vocab default detail (2-row categories + icon-only filter + dotless highlighter familiarity bar)
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                let view = VocabLibraryView(appState: appState, referenceDate: baseNow)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "vocab_default_detail_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 3. Vocab expanded same-article sentences + highlighted example translation
            do {
                let (appState, _, art1) = try makeRichFixture(theme: theme)
                let view = VocabLibraryView(
                    appState: appState,
                    initialExpandedSourceGroups: ["refresh:\(art1.id)"],
                    initialExpandExampleTranslations: true,
                    referenceDate: baseNow
                )
                .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "vocab_expanded_sentences_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 4. Vocab inline drawer expanded + themed custom mini calendar + sliding origin + red highlighter category
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                let view = VocabLibraryView(
                    appState: appState,
                    initialSelectedFilter: .unknown,
                    initialFilterDrawerOpen: true,
                    initialDatePreset: .custom,
                    initialCustomFrom: baseNow.addingTimeInterval(-6 * 86_400),
                    initialCustomTo: baseNow,
                    initialOriginFilter: .article,
                    referenceDate: baseNow
                )
                .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "vocab_filters_custom_date_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 5. Vocab collapsed active filter chips + empty state + green highlighter category
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                let view = VocabLibraryView(
                    appState: appState,
                    initialSelectedFilter: .mastered,
                    initialFilterDrawerOpen: false,
                    initialDatePreset: .olderThan7Days,
                    initialOriginFilter: .article,
                    referenceDate: baseNow
                )
                .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "vocab_filters_empty_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 6. Quiz active 2-key card (no keycaps, monochrome speaker)
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                appState.destination = .quiz
                appState.startQuiz(now: baseNow)
                let view = QuizView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_active_2key_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 7. Quiz extended 3-key card (不會 / 不熟 / 已掌握)
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                appState.destination = .quiz
                appState.setQuizIncludePosFamily(true, now: baseNow)
                appState.startQuiz(now: baseNow)
                // Advance until an extended card is displayed
                while let card = appState.currentQuizCard, !card.entry.entryKind.isExtended {
                    _ = appState.rateCurrentQuizCard(.good, now: baseNow)
                }
                let view = QuizView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_extended_3key_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 8. Quiz E -> T cloze unrevealed (`___`)
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                appState.destination = .quiz
                appState.startQuiz(now: baseNow)
                appState.toggleQuizHint()
                _ = appState.toggleQuizHintTranslation()
                let view = QuizView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_example_cloze_unrevealed_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 9. Quiz E -> T revealed after Space (answer + highlighted full Chinese)
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                appState.destination = .quiz
                appState.startQuiz(now: baseNow)
                appState.toggleQuizHint()
                _ = appState.toggleQuizHintTranslation()
                appState.revealQuizAnswer()
                let view = QuizView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_example_revealed_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }

            // 10. Quiz rewind & revise state (← amber revision banner + highlighted → return button)
            do {
                let (appState, _, _) = try makeRichFixture(theme: theme)
                appState.destination = .quiz
                appState.startQuiz(now: baseNow)
                _ = appState.rateCurrentQuizCard(.again, now: baseNow)
                appState.goToPreviousQuizCard()
                let view = QuizView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
                let path = try capture(view, name: "quiz_rewind_revise_\(suffix).png", to: outputDir)
                savedPaths.append(path)
            }
        }

        print("=== Phase 2.5 @1x Visual Capture Screenshots (\(savedPaths.count) files) ===")
        for path in savedPaths {
            print("  \(path)")
        }
        XCTAssertEqual(savedPaths.count, 20)
    }

    // MARK: - Offscreen @1x Snapshot Helper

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

        XCTAssertEqual(rep.pixelsWide, width)
        XCTAssertEqual(rep.pixelsHigh, height)
        XCTAssertGreaterThan(pngData.count, 5_000, "Screenshot \(name) should not be empty")
        XCTAssertTrue(hasPixelVariance(rep), "Screenshot \(name) appears completely blank")

        window.orderOut(nil)
        return fileURL.path
    }

    private func hasPixelVariance(_ rep: NSBitmapImageRep) -> Bool {
        let stepX = max(1, rep.pixelsWide / 24)
        let stepY = max(1, rep.pixelsHigh / 16)
        var firstColor: NSColor? = nil
        for y in stride(from: 0, to: rep.pixelsHigh, by: stepY) {
            for x in stride(from: 0, to: rep.pixelsWide, by: stepX) {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                if let first = firstColor {
                    if abs(c.redComponent - first.redComponent) > 0.02 ||
                       abs(c.greenComponent - first.greenComponent) > 0.02 ||
                       abs(c.blueComponent - first.blueComponent) > 0.02 {
                        return true
                    }
                } else {
                    firstColor = c
                }
            }
        }
        return false
    }

    private func resolveOutputDirectory() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                let out = dir.appendingPathComponent(".scratch/visual-checks/phase2.5", isDirectory: true)
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                return out
            }
            dir = dir.deletingLastPathComponent()
        }
        let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("phase2.5-visual-checks", isDirectory: true)
        try FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    private func makeRichFixture(theme: AppTheme) throws -> (AppState, ReadingService, Article) {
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

        let rows: [(String, String, String, String, String, String, Double)] = [
            (
                "refresh", "/ɹɪˈfɹɛʃ/", "動", "提神；重新整理",
                #"[{"pos":"動","zh":"提神；重新整理","en":"to revive or reload"}]"#,
                #"[{"en":"Sleep refreshes the body and the mind.","zh":"睡眠能為身心提神。"},{"en":"She refreshed the page.","zh":"她重新整理了頁面。"}]"#,
                6.1
            ),
            (
                "adapt", "/əˈdæpt/", "動", "適應；調整",
                #"[{"pos":"動","zh":"適應；調整","en":"to adjust to new conditions"}]"#,
                #"[{"en":"Models adapt quickly to new tasks.","zh":"模型能快速適應新任務。"}]"#,
                5.4
            ),
            (
                "adaptation", "/ˌæd.æpˈteɪ.ʃən/", "名", "適應；改編",
                #"[{"pos":"名","zh":"適應；改編","en":"the process of adapting"}]"#,
                #"[{"en":"Low-rank adaptation fine-tunes models efficiently.","zh":"低秩適應能高效率微調模型。"}]"#,
                4.8
            )
        ]

        for (lemma, ipa, pos, zh, defs, exs, freq) in rows {
            try refDB.execute(
                "INSERT INTO entries VALUES (?, ?, ?, ?, ?, ?, '[]', ?);",
                bindings: [.text(lemma), .text(ipa), .text(pos), .text(zh), .text(defs), .text(exs), .real(freq)]
            )
        }
        try refDB.execute("INSERT INTO inflections VALUES ('refreshes', 'refresh', '第三人稱單數');")
        try refDB.execute("INSERT INTO inflections VALUES ('refreshed', 'refresh', '過去式');")
        try refDB.execute("INSERT INTO inflections VALUES ('refreshing', 'refresh', '現在分詞');")
        try refDB.execute("INSERT INTO relations VALUES ('adapt', 'adaptation', 'pos_family', 1);")

        let service = ReadingService(userDB: userDB, referenceDictionary: ReferenceDictionary(database: refDB))
        let art1 = try service.importArticle(
            title: "Critical thinking when agents do the work",
            rawBody: "Taking a short break can refresh your judgment. Getting fast answers is refreshing in a busy day. Re-reading helps refresh the model.",
            now: baseNow.addingTimeInterval(-3600)
        )
        _ = try service.importArticle(
            title: "Deliberate Review and Retention",
            rawBody: "Spaced cards refresh memory right before it fades. Models adapt quickly when reviewed.",
            now: baseNow
        )

        _ = try service.collectActiveWord(
            lemma: "refresh",
            displayForm: "refresh",
            origin: .article(articleId: art1.id, focusIndex: 2),
            now: baseNow
        )
        _ = try service.collectActiveWord(
            lemma: "adapt",
            displayForm: "adapt",
            origin: .article(articleId: art1.id, focusIndex: 1),
            now: baseNow
        )
        try service.saveExampleTranslations([
            (sourceText: "Taking a short break can refresh your judgment.", translatedZh: "短暫休息能為你的判斷力提神。")
        ])

        let appState = AppState(service: service)
        appState.updatePreferences { $0.theme = theme }
        appState.reloadAll(now: baseNow)
        return (appState, service, art1)
    }
}
