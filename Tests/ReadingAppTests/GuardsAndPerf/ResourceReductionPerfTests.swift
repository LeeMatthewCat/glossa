import AppKit
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
private final class BenchmarkNeuralTTSBackend: NeuralTTSBackend {
    var didCleanup = false
    private let syntheticWAV: Data

    init() {
        // Real 24kHz mono 16-bit PCM WAV (~10s per utterance = ~480 KB, matching Kokoro-82M output format)
        let sampleCount = 24_000 * 10
        var wav = Data(capacity: 44 + sampleCount * 2)
        wav.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // RIFF
        let fileSize = UInt32(36 + sampleCount * 2).littleEndian
        withUnsafeBytes(of: fileSize) { wav.append(contentsOf: $0) }
        wav.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // WAVE
        wav.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // fmt
        let fmtSize = UInt32(16).littleEndian
        withUnsafeBytes(of: fmtSize) { wav.append(contentsOf: $0) }
        let audioFormat = UInt16(1).littleEndian
        let channels = UInt16(1).littleEndian
        let sampleRate = UInt32(24_000).littleEndian
        let byteRate = UInt32(24_000 * 2).littleEndian
        let blockAlign = UInt16(2).littleEndian
        let bitsPerSample = UInt16(16).littleEndian
        withUnsafeBytes(of: audioFormat) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: channels) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: sampleRate) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: byteRate) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: blockAlign) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: bitsPerSample) { wav.append(contentsOf: $0) }
        wav.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // data
        let dataSize = UInt32(sampleCount * 2).littleEndian
        withUnsafeBytes(of: dataSize) { wav.append(contentsOf: $0) }
        wav.append(Data(count: sampleCount * 2))
        self.syntheticWAV = wav
    }

    func inspectInitialModelState() -> NeuralTTSModelState { .ready(diskSizeBytes: 438_000_000) }
    func downloadedVoiceIds() -> Set<String> { ["af_heart"] }
    func downloadAndCompileBaseModel(onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void) async throws -> Int64 { 438_000_000 }
    func deleteAllModelFiles() async throws {}
    func ensureVoiceDownloaded(_ voiceId: String, onProgress: @escaping @MainActor (Double) -> Void) async throws { onProgress(1.0) }
    func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {}
    func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
        var copy = syntheticWAV
        if let firstByte = text.utf8.first {
            copy[44] = firstByte
        }
        return copy
    }
    func cleanupLoadedModels() async { didCleanup = true }
    func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws { onFinish() }
    func stopAudioPlayback() {}
}

@MainActor
private final class BenchmarkSystemSpeechBackend: SystemSpeechBackend {
    func availableEnglishVoices() -> [SystemVoiceDescriptor] {
        [SystemVoiceDescriptor(id: "com.apple.voice.compact.en-US.Samantha", name: "Samantha", language: "en-US", qualityRank: 2)]
    }
    func speak(
        text: String,
        voiceIdentifier: String?,
        rate: Float,
        onFinish: @escaping @Sendable () -> Void
    ) {
        onFinish()
    }
    func stopImmediately() {}
}

/// Hermetic Release benchmark measuring CPU (ms), GPU/texture backing (MB & offscreen passes),
/// RAM (phys_footprint MB), and interaction speed (ms) under identical workloads.
@MainActor
final class ResourceReductionPerfTests: XCTestCase {

    private static func makeApp() {
        NSApplication.shared.setActivationPolicy(.prohibited)
    }

    private static func pumpRunLoop(_ seconds: TimeInterval = 0.02) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func cpuTimeMs() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user = Double(usage.ru_utime.tv_sec) * 1000.0 + Double(usage.ru_utime.tv_usec) / 1000.0
        let sys = Double(usage.ru_stime.tv_sec) * 1000.0 + Double(usage.ru_stime.tv_usec) / 1000.0
        return user + sys
    }

    private static func physFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return -1 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }

    private static func resolveRefDBPath() -> String? {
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

    private static func makeHighResPNG(width: Int, height: Int, seed: Int) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for y in stride(from: 0, to: height, by: 4) {
            let r = UInt8((y + seed * 31) % 256)
            for x in stride(from: 0, to: width, by: 4) {
                let idx = y * bytesPerRow + x * 4
                pixels[idx] = r
                pixels[idx + 1] = UInt8((x + seed * 17) % 256)
                pixels[idx + 2] = UInt8((x ^ y) % 256)
                pixels[idx + 3] = 255
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImage, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    private static func makeRichArticleBody(sentenceCount: Int, imageFileNames: [String] = []) -> String {
        let templates = [
            "modern autonomous coding agents can accelerate routine software engineering tasks while still requiring careful architectural judgment from experienced developers.",
            "when readers examine dense technical essays over many paragraphs, smooth scrolling and immediate sentence focus transitions preserve deep cognitive concentration.",
            "researchers observed that subtle terminology shifts across consecutive sections often reveal hidden assumptions about system reliability and user workflow design.",
            "although automated summaries compress lengthy arguments into brief bullet points, direct engagement with primary text builds durable analytical intuition.",
            "in complex interactive applications, excessive view hierarchy invalidation on the main thread causes noticeable frame drops even when overall processor utilization looks modest.",
            "careful profiling separates perceived latency caused by redundant layout passes from genuine computational bottlenecks inside storage or tokenization pipelines."
        ]
        var blocks: [String] = []
        var current: [String] = []
        var imgIdx = 0
        for i in 0..<sentenceCount {
            current.append("Section \(i + 1) discusses how " + templates[i % templates.count])
            if current.count == 7 || i == sentenceCount - 1 {
                blocks.append(current.joined(separator: " "))
                current = []
                if imgIdx < imageFileNames.count && ((i + 1) % 21 == 0) {
                    blocks.append("![Diagram \(imgIdx + 1)](https://example.com/img-\(imgIdx).png)")
                    imgIdx += 1
                }
            }
        }
        return blocks.joined(separator: "\n\n")
    }

    private static func findSubviews<T: NSView>(of type: T.Type, in root: NSView) -> [T] {
        var result: [T] = []
        if let match = root as? T { result.append(match) }
        for child in root.subviews { result.append(contentsOf: findSubviews(of: type, in: child)) }
        return result
    }

    private struct LayerGPUStats {
        var decodedImageBytes: Int64 = 0
        var imageCount: Int = 0
        var backdropLayerCount: Int = 0
        var filterLayerCount: Int = 0
        var shadowLayerCount: Int = 0
        var offscreenBackingBytes: Int64 = 0
        var totalLayers: Int = 0
        var webViewCount: Int = 0
    }

    private static func auditGPU(in rootView: NSView, backingScale: CGFloat = 2.0) -> LayerGPUStats {
        var stats = LayerGPUStats()
        var seenImages = Set<ObjectIdentifier>()

        var stack: [CALayer] = []
        if let rootLayer = rootView.layer {
            stack.append(rootLayer)
        }
        while let layer = stack.popLast() {
            stats.totalLayers += 1
            let className = NSStringFromClass(type(of: layer))
            if className.contains("Backdrop") {
                stats.backdropLayerCount += 1
                let pxW = Int64(ceil(layer.bounds.width * backingScale))
                let pxH = Int64(ceil(layer.bounds.height * backingScale))
                stats.offscreenBackingBytes += max(0, pxW * pxH * 4)
            }
            if let filters = layer.filters, !filters.isEmpty {
                stats.filterLayerCount += 1
                let pxW = Int64(ceil(layer.bounds.width * backingScale))
                let pxH = Int64(ceil(layer.bounds.height * backingScale))
                stats.offscreenBackingBytes += max(0, pxW * pxH * 4 * 2) // ping-pong blur surface
            }
            if layer.shadowOpacity > 0.001 && layer.shadowRadius > 0.01 {
                stats.shadowLayerCount += 1
                let pad = layer.shadowRadius * 2.0
                let pxW = Int64(ceil((layer.bounds.width + pad * 2) * backingScale))
                let pxH = Int64(ceil((layer.bounds.height + pad * 2) * backingScale))
                stats.offscreenBackingBytes += max(0, pxW * pxH * 4)
            }
            if let contents = layer.contents {
                let cfObj = contents as CFTypeRef
                if CFGetTypeID(cfObj) == CGImage.typeID {
                    let cg = cfObj as! CGImage
                    let id = ObjectIdentifier(cg)
                    if seenImages.insert(id).inserted {
                        stats.imageCount += 1
                        stats.decodedImageBytes += Int64(cg.bytesPerRow * cg.height)
                    }
                }
            }
            if let subs = layer.sublayers {
                stack.append(contentsOf: subs)
            }
        }
        // Inspect NSImageView bitmaps as well
        for iv in findSubviews(of: NSImageView.self, in: rootView) {
            if let img = iv.image, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let id = ObjectIdentifier(cg)
                if seenImages.insert(id).inserted {
                    stats.imageCount += 1
                    stats.decodedImageBytes += Int64(cg.bytesPerRow * cg.height)
                }
            }
        }
        // Count live WKWebView instances
        func walkViews(_ view: NSView) {
            if NSStringFromClass(type(of: view)).contains("WebView") {
                stats.webViewCount += 1
            }
            for sub in view.subviews { walkViews(sub) }
        }
        walkViews(rootView)
        return stats
    }

    private static func readVmmapGraphicsSummary() -> String {
        let pipe = Pipe()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap")
        proc.arguments = ["-summary", "\(getpid())"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return "" }
            return text.split(separator: "\n")
                .filter { line in
                    line.contains("CG image") || line.contains("CoreAnimation") || line.contains("IOSurface") || line.contains("Physical footprint:")
                }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: " | ")
        } catch {
            return ""
        }
    }

    func testEndToEndResourceAndSpeedBenchmark() throws {
        guard ProcessInfo.processInfo.environment["RUN_RESOURCE_BENCHMARK"] == "1" else {
            throw XCTSkip("Set RUN_RESOURCE_BENCHMARK=1 to run end-to-end resource reduction benchmark.")
        }

        Self.makeApp()
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-res-bench-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let dbPath = tempRoot.appendingPathComponent("user.sqlite").path
        let imageCacheDir = tempRoot.appendingPathComponent("images", isDirectory: true)
        let refPath = Self.resolveRefDBPath()
        let service = try ReadingService(
            userDBPath: dbPath,
            referenceDBPath: refPath,
            apiKeyStore: InMemoryAPIKeyStore(),
            imageCache: ArticleImageCache(rootDirectory: imageCacheDir)
        )

        // Pre-seed 30 rich articles (~110 sentences each = ~3,300 sentences total)
        let longBody110 = Self.makeRichArticleBody(sentenceCount: 110)
        var seededIds: [String] = []
        for i in 0..<29 {
            let art = try service.importArticle(
                title: "Engineering Essay #\(i + 1): Calm Reading Architecture",
                rawBody: longBody110
            )
            seededIds.append(art.id)
        }

        // Seed 1 rich 216-sentence hero article containing 8 high-res 2800x1900 images
        let imageFiles = (0..<8).map { "img-\($0).png" }
        var heroBody = Self.makeRichArticleBody(sentenceCount: 216, imageFileNames: imageFiles)
        for i in 0..<8 {
            heroBody = heroBody.replacingOccurrences(
                of: "https://example.com/img-\(i).png",
                with: "https://example.com/asset-\(i).png"
            )
        }
        let heroArticle = try service.importArticle(
            title: "Hero Rich Essay: Critical Thinking When Agents Build Software",
            rawBody: heroBody
        )
        // Save 8 real 2800x1900 PNGs into ArticleImageCache and rewrite blocks to local cached filenames
        let pngData = Self.makeHighResPNG(width: 2800, height: 1900, seed: 3)
        var heroBlocks = heroArticle.blocks
        var localImgIdx = 0
        for idx in heroBlocks.indices {
            if case .image(let url, _, let caption) = heroBlocks[idx], localImgIdx < 8 {
                let fileName = try service.imageCache.saveImage(data: pngData, articleId: heroArticle.id, index: localImgIdx)
                heroBlocks[idx] = .image(source: url, fileName: fileName, caption: caption)
                localImgIdx += 1
            }
        }
        let updatedHero = Article(
            id: heroArticle.id,
            title: heroArticle.title,
            rawBody: heroArticle.rawBody,
            paragraphs: heroArticle.paragraphs,
            sentenceCount: heroArticle.sentenceCount,
            farthestFocusIndex: 0,
            lastFocusIndex: 0,
            createdAt: heroArticle.createdAt,
            updatedAt: Date(),
            lang: heroArticle.lang,
            blocks: heroBlocks,
            sourceURL: heroArticle.sourceURL
        )
        try service.userDB.deleteArticle(id: heroArticle.id)
        try service.userDB.insertArticle(updatedHero)

        // Pre-seed 320 vocab entries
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
            "expert", "explicit", "exploit", "export", "expose", "external", "extract", "facilitate", "factor",
            "feature", "federal", "feedback", "field", "figure", "final", "finance", "finite", "flexible",
            "focus", "format", "formula", "forthcoming", "foundation", "framework", "function", "fundamental",
            "further", "generate", "global", "goal", "grade", "grant", "guarantee", "guideline", "hence",
            "hypothesis", "identical", "identify", "ideology", "illustrate", "image", "immigrate", "impact"
        ]
        for (idx, word) in seedWords.enumerated() {
            _ = try service.collectActiveWord(
                lemma: word,
                origin: .article(articleId: seededIds[idx % seededIds.count], focusIndex: (idx % 30) + 1)
            )
            if idx % 3 == 0 {
                _ = try service.setFamiliarity(lemma: word, familiarity: .learning)
            }
            if idx % 5 == 0 {
                _ = try service.addTag("Core", toLemma: word)
            }
        }

        // Warm onboarding caches like a fresh launch that just finished onboarding
        OnboardingReaderStageView.prewarmDefaultMetrics()
        _ = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: false)
        _ = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: true)

        // Setup speech service & AppState
        let neuralBackend = BenchmarkNeuralTTSBackend()
        let sysBackend = BenchmarkSystemSpeechBackend()
        let speechService = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            idleUnloadTimeoutSeconds: 0.05
        )
        let appState = AppState(service: service, speechService: speechService, didUserDatabaseExistBeforeLaunch: true)
        appState.updatePreferences { $0.speechEngine = .localNeural }
        let host = OnboardingSandboxHost.makeMainAppHost(
            appState: appState,
            speechService: SystemSpeechService(backend: sysBackend)
        )
        host.controller.completeTransitionToMainApp()

        // Generate 30 neural TTS WAV utterances (populating audioCache ~14.4 MB)
        for i in 0..<30 {
            appState.speak("Benchmark sentence number \(i) examining calm reading architecture and efficiency.")
            Self.pumpRunLoop(0.01)
        }
        appState.stopSpeaking()

        // Warm dictionary caches + corpus index with 400 lookups
        var lookupWords: [String] = []
        for word in seedWords {
            _ = try service.lookupWord(surfaceForm: word)
            lookupWords.append(word)
        }
        for i in 0..<80 {
            _ = try service.lookupWord(surfaceForm: seedWords[i % seedWords.count] + "s")
        }
        _ = try service.vocabDetail(lemma: "reliability")

        // Render 8 high-res images into cache via NSImage (simulating user scrolling through hero article)
        let heroImageViews: [RichVisualBlockView] = heroBlocks.compactMap { block in
            if case .image(_, let localName, _) = block, let localName,
               let url = service.cachedImageURL(articleId: heroArticle.id, fileName: localName) {
                return RichVisualBlockView(
                    block: block,
                    articleId: heroArticle.id,
                    baseBodySize: 20,
                    theme: .paper,
                    palette: appState.palette,
                    imageFileURL: url,
                    onOpenURL: { _ in }
                )
            }
            return nil
        }

        // --- Start measured active CPU + Speed workload ---
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1220, height: 820),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        let rootHost = NSHostingView(rootView: OnboardingPreviewHostView(host: host))
        rootHost.frame = NSRect(x: 0, y: 0, width: 1220, height: 820)
        window.contentView = rootHost
        window.layoutIfNeeded()
        rootHost.layoutSubtreeIfNeeded()
        rootHost.displayIfNeeded()
        Self.pumpRunLoop(0.05)

        let cpuStart = Self.cpuTimeMs()

        // 1. AppState reloads
        for _ in 0..<5 {
            appState.reloadAll()
            rootHost.layoutSubtreeIfNeeded()
        }

        // 2. Open hero rich 216-sentence article inside full OnboardingPreviewHostView
        let tOpen = CFAbsoluteTimeGetCurrent()
        appState.openArticle(id: heroArticle.id)
        rootHost.layoutSubtreeIfNeeded()
        rootHost.displayIfNeeded()
        Self.pumpRunLoop(0.05)
        let articleOpenMs = (CFAbsoluteTimeGetCurrent() - tOpen) * 1000.0

        // 3. Focus jump 20 steps
        var focusTimes: [Double] = []
        for step in 1...20 {
            let t = CFAbsoluteTimeGetCurrent()
            appState.pendingReaderFocusIndex = step
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            rootHost.layoutSubtreeIfNeeded()
            rootHost.displayIfNeeded()
            focusTimes.append((CFAbsoluteTimeGetCurrent() - t) * 1000.0)
        }

        // 4. Scroll 40 steps
        var scrollTimes: [Double] = []
        if let scrollView = Self.findSubviews(of: NSScrollView.self, in: rootHost).first {
            let docHeight = scrollView.documentView?.frame.height ?? 10_000
            let stepY = max(160.0, min(420.0, docHeight / 45.0))
            for i in 1...40 {
                let t = CFAbsoluteTimeGetCurrent()
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(i) * stepY))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                rootHost.layoutSubtreeIfNeeded()
                rootHost.displayIfNeeded()
                scrollTimes.append((CFAbsoluteTimeGetCurrent() - t) * 1000.0)
            }
        }

        // 5. Render all 8 high-res images explicitly inside an offscreen window (to measure peak Reader image GPU/RAM)
        let imgWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 5000),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let imgStack = VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(heroImageViews.enumerated()), id: \.offset) { _, v in v }
        }
        let imgHost = NSHostingView(rootView: imgStack)
        imgHost.frame = NSRect(x: 0, y: 0, width: 920, height: 5000)
        imgWindow.contentView = imgHost
        imgHost.layoutSubtreeIfNeeded()
        imgHost.displayIfNeeded()

        // 6. Toggle InArticleFontSizeCapsule overlay to audit GPU layers (with capsule visible)
        appState.isInArticleFontSizeAdjusting = true
        rootHost.layoutSubtreeIfNeeded()
        rootHost.displayIfNeeded()

        // 7. Word lookups (20x)
        var lookupTimes: [Double] = []
        for i in 0..<20 {
            let word = lookupWords[i * 10]
            let t = CFAbsoluteTimeGetCurrent()
            _ = try service.lookupWord(surfaceForm: word)
            lookupTimes.append((CFAbsoluteTimeGetCurrent() - t) * 1000.0)
        }

        // 8. Switch to Vocab library & run 15 filter/search + detail updates
        appState.destination = .vocab
        rootHost.layoutSubtreeIfNeeded()
        rootHost.displayIfNeeded()
        var vocabTimes: [Double] = []
        for q in ["con", "rel", "aut", "pro", "com", "ex", "an", "dev", "str", "par", "mod", "sys", "arc", "cog", ""] {
            let t = CFAbsoluteTimeGetCurrent()
            _ = try service.queryVocab(filter: .all, criteria: VocabListCriteria(searchQuery: q))
            vocabTimes.append((CFAbsoluteTimeGetCurrent() - t) * 1000.0)
        }
        for word in ["reliability", "autonomous", "architectural", "concentration", "workflow"] {
            _ = try service.vocabDetail(lemma: word)
        }

        let cpuElapsedMs = Self.cpuTimeMs() - cpuStart

        // Switch back to reader with capsule to capture live GPU stats across both host + image stack
        appState.destination = .reader(articleId: heroArticle.id)
        rootHost.layoutSubtreeIfNeeded()
        rootHost.displayIfNeeded()
        Self.pumpRunLoop(0.05)

        let rootGPU = Self.auditGPU(in: rootHost)
        let imgGPU = Self.auditGPU(in: imgHost)
        let totalGPUBackingMB = Double(rootGPU.decodedImageBytes + rootGPU.offscreenBackingBytes + imgGPU.decodedImageBytes) / (1024.0 * 1024.0)
        let totalOffscreenPasses = rootGPU.backdropLayerCount + rootGPU.filterLayerCount + rootGPU.shadowLayerCount

        // Trigger idle/background notification so idle-cleanup behavior is measured at steady-state RAM
        NotificationCenter.default.post(name: NSApplication.didHideNotification, object: NSApplication.shared)
        Self.pumpRunLoop(0.15)
        let steadyFootprintMB = Self.physFootprintMB()
        let vmmapSummary = Self.readVmmapGraphicsSummary()

        let focusAvg = focusTimes.reduce(0, +) / Double(max(1, focusTimes.count))
        let scrollAvg = scrollTimes.reduce(0, +) / Double(max(1, scrollTimes.count))
        let lookupAvg = lookupTimes.reduce(0, +) / Double(max(1, lookupTimes.count))
        let vocabAvg = vocabTimes.reduce(0, +) / Double(max(1, vocabTimes.count))

        print(String(format: "[RES-BENCH] IMAGES_LOADED=%d", heroImageViews.count))
        print(String(format: "[RES-BENCH] CPU_MS=%.2f", cpuElapsedMs))
        print(String(format: "[RES-BENCH] RAM_MB=%.2f", steadyFootprintMB))
        print(String(
            format: "[RES-BENCH] GPU_MB=%.2f (rootDecoded=%.2f rootOffscreen=%.2f imgDecoded=%.2f passes=%d backdrop=%d filter=%d shadow=%d layers=%d)",
            totalGPUBackingMB,
            Double(rootGPU.decodedImageBytes) / 1_048_576.0,
            Double(rootGPU.offscreenBackingBytes) / 1_048_576.0,
            Double(imgGPU.decodedImageBytes) / 1_048_576.0,
            totalOffscreenPasses,
            rootGPU.backdropLayerCount,
            rootGPU.filterLayerCount,
            rootGPU.shadowLayerCount,
            rootGPU.totalLayers
        ))
        print(String(
            format: "[RES-BENCH] SPEED open=%.2fms focusAvg=%.2fms scrollAvg=%.2fms lookupAvg=%.3fms vocabAvg=%.2fms",
            articleOpenMs, focusAvg, scrollAvg, lookupAvg, vocabAvg
        ))
        print("[RES-BENCH] VMMAP \(vmmapSummary)")

        window.orderOut(nil)
        imgWindow.orderOut(nil)
    }
}
