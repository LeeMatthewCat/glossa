import Foundation
import ReadingCore

/// 通用開發沙盒：使用獨立 Bundle ID、隔離資料庫與「假 AI」腳本傳輸層，
/// 不連網、不需要 API 金鑰、不影響正式 App 資料，供 3-2、3-3 及後續各階段重複驗證。
///
/// 啟動方式：`scripts/run-dev-sandbox.sh`（環境變數 `READING_APP_SANDBOX=1`）。
/// - 隔離資料夾：`~/Library/Caches/Glossa-Sandbox/dev/`（與正式 `Application Support/Glossa` 完全分開）
/// - 預設保留使用者測試資料且初始化具備冪等性；傳入 `READING_SANDBOX_RESET=1`（或 `--reset`）可清空重建。
/// - `READING_SANDBOX_LATENCY_MS`（預設 350）：模擬 AI 回應延遲，方便觀察載入中狀態與防抖。
enum DevSandbox {
    static let environmentKey = "READING_APP_SANDBOX"
    static let environmentValue = "1"
    static let mockUpdateEnvironmentKey = "READING_SANDBOX_MOCK_UPDATE"
    static let mockUpdateArgumentFlag = "--mock-update"
    static let mockKeychainEnvironmentKey = "READING_SANDBOX_MOCK_KEYCHAIN"
    static let mockKeychainArgumentFlag = "--mock-keychain"
    static let mockKeychainCorruptEnvironmentKey = "READING_SANDBOX_MOCK_KEYCHAIN_CORRUPT"
    static let mockKeychainCorruptArgumentFlag = "--mock-keychain-corrupt"
    static let sandboxKeychainServiceName = "local.glossa.sandbox.apikeys"
    static let sandboxEncryptedKeyFileName = "sandbox-api-keys.enc"
    static let bundleIdentifier = "local.glossa.sandbox"
    static let appDisplayName = "Glossa 開發沙盒"
    static let windowTitle = "Glossa ・ 開發沙盒"

    enum MockKeychainMode: Equatable, Sendable {
        case interactivePrompt
        case corruptedLocalFile
    }

    static var isRequested: Bool {
        ProcessInfo.processInfo.environment[environmentKey] == environmentValue
    }

    private static func isFeatureFlagRequested(
        environmentKey: String,
        argumentFlag: String,
        environment: [String: String],
        arguments: [String]
    ) -> Bool {
        environment[environmentKey] == "1" || arguments.contains(argumentFlag)
    }

    static func isMockUpdateRequested(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        isFeatureFlagRequested(
            environmentKey: mockUpdateEnvironmentKey,
            argumentFlag: mockUpdateArgumentFlag,
            environment: environment,
            arguments: arguments
        )
    }

    static func isMockKeychainRequested(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        isFeatureFlagRequested(
            environmentKey: mockKeychainEnvironmentKey,
            argumentFlag: mockKeychainArgumentFlag,
            environment: environment,
            arguments: arguments
        )
    }

    static func isMockKeychainCorruptRequested(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        isFeatureFlagRequested(
            environmentKey: mockKeychainCorruptEnvironmentKey,
            argumentFlag: mockKeychainCorruptArgumentFlag,
            environment: environment,
            arguments: arguments
        )
    }

    static func resolvedMockKeychainMode(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> MockKeychainMode? {
        if isMockKeychainCorruptRequested(environment: environment, arguments: arguments) {
            return .corruptedLocalFile
        }
        if isMockKeychainRequested(environment: environment, arguments: arguments) {
            return .interactivePrompt
        }
        return nil
    }

    static func makeMockDualKeyStore(
        mode: MockKeychainMode,
        directory: URL,
        currentAppVersion: String = AppVersion.resolveCurrent().rawValue,
        fileManager: FileManager = .default,
        promptHandler: @escaping MockSandboxKeychainBackend.PromptHandler = MockSandboxKeychainBackend.defaultPromptHandler
    ) -> DualModeAPIKeyStore {
        let encFileURL = directory.appendingPathComponent(sandboxEncryptedKeyFileName)
        let localFileStore = LocalEncryptedAPIKeyStore(fileURL: encFileURL)

        let initialKeys: [AIProviderKind: String]
        let storageMode: APIKeyStorageMode
        switch mode {
        case .corruptedLocalFile:
            try? Data("corrupted-sandbox-encrypted-file".utf8).write(to: encFileURL, options: .atomic)
            initialKeys = [:]
            storageMode = .localEncryptedFile
        case .interactivePrompt:
            try? fileManager.removeItem(at: encFileURL)
            initialKeys = [.google: "SANDBOX-FAKE-KEY"]
            storageMode = .keychain
        }

        let mockBackend = MockSandboxKeychainBackend(
            initialKeys: initialKeys,
            serviceName: sandboxKeychainServiceName,
            initiallyPermanentlyAllowed: false,
            promptHandler: promptHandler
        )
        return DualModeAPIKeyStore(
            keychainStore: KeychainAPIKeyStore(
                serviceName: sandboxKeychainServiceName,
                backend: mockBackend
            ),
            localFileStore: localFileStore,
            preferencesStore: InMemoryAPIKeyStoragePreferencesStore(
                storageMode: storageMode,
                authorizedKeychainAppVersion: nil
            ),
            currentAppVersion: currentAppVersion
        )
    }

    static var directory: URL {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
        return caches
            .appendingPathComponent("Glossa-Sandbox", isDirectory: true)
            .appendingPathComponent("dev", isDirectory: true)
    }

    /// 沙盒內使用的假 AI 模型；上下文窗口取 8K，讓 17 句的 3-2 測試文章分成兩批惰性掃描（0–11、12–16）。
    static let sandboxModel = AIModelConfig(
        provider: .google,
        modelId: "sandbox-scripted-model",
        inputTokenLimit: 8_192
    )

    struct SeededArticles: Sendable {
        let phase32Article: Article
        let phase33Article: Article
    }

    @MainActor
    static func makeAppState(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> AppState {
        let fm = FileManager.default
        let dir = directory
        let shouldReset = environment["READING_SANDBOX_RESET"] == "1"
        if shouldReset {
            try? fm.removeItem(at: dir)
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let latencyMs = environment["READING_SANDBOX_LATENCY_MS"].flatMap(Int.init) ?? 350
        let mockUpdateEnabled = isMockUpdateRequested(environment: environment, arguments: arguments)
        let mockKeychainMode = resolvedMockKeychainMode(environment: environment, arguments: arguments)

        do {
            let userDB = try UserDatabase(path: dir.appendingPathComponent("user.sqlite").path)
            let refDict: ReferenceDictionary?
            if let refPath = AppState.resolveReferenceDatabasePath() {
                refDict = try? ReferenceDictionary(path: refPath)
            } else {
                refDict = nil
            }
            let sandboxDualKeyStore = mockKeychainMode.map {
                makeMockDualKeyStore(mode: $0, directory: dir, fileManager: fm)
            }

            let service = ReadingService(
                userDB: userDB,
                referenceDictionary: refDict,
                systemDictionary: SystemDictionaryService(),
                aiTransport: DevSandboxScriptedTransport(latencyNanoseconds: UInt64(max(0, latencyMs)) * 1_000_000),
                apiKeyStore: sandboxDualKeyStore ?? InMemoryAPIKeyStore(initialKeys: [.google: "SANDBOX-FAKE-KEY"]),
                imageCache: ArticleImageCache(rootDirectory: dir.appendingPathComponent("article-images", isDirectory: true))
            )
            let seeded = try seed(service: service, userDB: userDB)
            let sandboxSpeech = CompositeSpeechService.makeDefault(
                modelsDirectory: dir.appendingPathComponent("TTSModels", isDirectory: true)
            )
            let mockDriver: MockSandboxUpdateDriver? = mockUpdateEnabled
                ? MockSandboxUpdateDriver(failFirstDownloadAttempt: true)
                : nil
            let updateController = AppUpdateController(
                driver: mockDriver ?? NoOpUpdateDriver(),
                settingsStore: InMemoryUpdateSettingsStore(),
                // 模擬模式固定於非靜音時段判定，確保任何時間啟動 --mock-update 都能立即預覽更新流程
                policy: AppUpdateQuietHoursPolicy(startHour: 0, endHour: 0)
            )
            let state = AppState(
                service: service,
                speechService: sandboxSpeech,
                updateController: updateController,
                apiKeyStorageStore: sandboxDualKeyStore
            )
            if mockKeychainMode == .interactivePrompt {
                state.preKeychainPromptYieldNanoseconds = 350_000_000
            }
            mockDriver?.onMockRelaunch = { [weak state] release in
                state?.sidebarNotices.dismiss(id: AppState.appUpdateNoticeId)
                state?.showSidebarToast(
                    badge: .info,
                    title: "沙盒模擬重啟",
                    description: "（沙盒模擬）\(release.displayVersion) 驗證通過並已模擬重啟，未改動本機執行檔。",
                    duration: .long
                )
            }
            if mockUpdateEnabled {
                state.updateController.startLifecycle()
            }
            state.openArticle(id: seeded.phase33Article.id, focusIndex: 0)
            return state
        } catch {
            fatalError("開發沙盒初始化失敗：\(error)")
        }
    }

    /// 冪等初始化：設定假 AI 模型並預載 3-2 與 3-3 兩篇測試文章。
    /// 重複呼叫不會產生重複文章，也不會重置已升版快取或使用者的測試資料。
    @discardableResult
    static func seed(service: ReadingService, userDB: UserDatabase) throws -> SeededArticles {
        var config = (try? service.getAISettingsConfig()) ?? AISettingsConfig()
        if config.textModels.isEmpty {
            config.textModels = [sandboxModel]
            if config.decisionModels.isEmpty {
                config.decisionModels = [
                    AIModelConfig(provider: .google, modelId: "gemini-decision-1", inputTokenLimit: 128_000)
                ]
            }
            config.phraseDetectionEnabled = true
            config.properNounDetectionEnabled = true
            try service.saveAISettingsConfig(config)
        }

        let existingArticles = try service.listArticles()

        let phase32Article: Article
        if let existing = existingArticles.first(where: { $0.title == DevSandboxFixture.Phase32Article.title }) {
            phase32Article = existing
        } else {
            phase32Article = try service.importArticle(
                title: DevSandboxFixture.Phase32Article.title,
                rawBody: DevSandboxFixture.Phase32Article.rawBody
            )
        }

        let phase33Article: Article
        if let existing = existingArticles.first(where: { $0.title == DevSandboxFixture.Phase33Article.title }) {
            phase33Article = existing
        } else {
            phase33Article = try service.importArticle(
                title: DevSandboxFixture.Phase33Article.title,
                rawBody: DevSandboxFixture.Phase33Article.rawBody
            )
            try seedPhase33LegacyCaches(article: phase33Article, userDB: userDB)
        }

        try seedPhase63MorphemeScenariosIfNeeded(
            service: service,
            userDB: userDB,
            phase32Article: phase32Article
        )

        return SeededArticles(phase32Article: phase32Article, phase33Article: phase33Article)
    }

    /// Phase 6-3.7 (#150): 冪等預置詞素庫（字根／前綴／後綴獨立 FSRS 三段狀態、進行中與已解鎖字根）、
    /// 詞素測驗（今日到期複習＋未完成續考進度），以及「詞素庫 · <拼法>」與文章出處代表字。
    /// 僅在離線詞典具備 Schema v2 詞素表且尚未建立詞素進度時執行，不覆寫使用者操作。
    private static func seedPhase63MorphemeScenariosIfNeeded(
        service: ReadingService,
        userDB: UserDatabase,
        phase32Article: Article,
        now: Date = Date()
    ) throws {
        let existingFSRS = try userDB.fetchAllMorphemeFSRSStates()
        let existingRootProgress = try userDB.fetchAllRootBrowseProgress()
        guard existingFSRS.isEmpty, existingRootProgress.isEmpty else { return }

        let rootSnapshot = try service.queryRootLibrary()
        let prefixAtlas = try service.queryAffixAtlas(kind: .prefix, now: now)
        let suffixAtlas = try service.queryAffixAtlas(kind: .suffix, now: now)
        guard !rootSnapshot.items.isEmpty || !prefixAtlas.allItems.isEmpty || !suffixAtlas.allItems.isEmpty else {
            return
        }

        func pickRoot(preferredIds: [String], excluding: Set<String>) -> WordRootLibraryItem? {
            for id in preferredIds {
                if !excluding.contains(id), let hit = rootSnapshot.items.first(where: { $0.allomorphId == id }) {
                    return hit
                }
            }
            return rootSnapshot.items.first { !excluding.contains($0.allomorphId) }
        }

        func pickAffix(from items: [MorphemeAffixLibraryItem], preferredIds: [String], excluding: Set<String>) -> MorphemeAffixLibraryItem? {
            for id in preferredIds {
                if !excluding.contains(id), let hit = items.first(where: { $0.affixId == id }) {
                    return hit
                }
            }
            return items.first { !excluding.contains($0.affixId) }
        }

        // 1. Roots: in-progress + learning, quiz-unlocked + mastered, unknown (due)
        var usedRoots: Set<String> = []
        if let rootInProgress = pickRoot(preferredIds: ["ject", "struct", "spect"], excluding: usedRoots) {
            usedRoots.insert(rootInProgress.allomorphId)
            let midIndex = max(0, min(rootInProgress.commonWordCount - 2, max(0, (rootInProgress.commonWordCount * 2) / 3 - 1)))
            _ = try service.recordRootBrowseProgress(
                allomorphId: rootInProgress.allomorphId,
                viewedIndex: midIndex,
                now: now.addingTimeInterval(-120)
            )
            _ = try service.setMorphemeFamiliarity(
                kind: .root,
                morphemeId: rootInProgress.allomorphId,
                familiarity: .learning,
                now: now.addingTimeInterval(-120)
            )
            try service.recordMorphemeVisit(
                kind: .root,
                morphemeId: rootInProgress.allomorphId,
                now: now.addingTimeInterval(-60)
            )
        }

        if let rootUnlocked = pickRoot(preferredIds: ["port", "duc", "fer"], excluding: usedRoots) {
            usedRoots.insert(rootUnlocked.allomorphId)
            let unlockIndex = max(0, rootUnlocked.commonWordCount - 1)
            _ = try service.recordRootBrowseProgress(
                allomorphId: rootUnlocked.allomorphId,
                viewedIndex: unlockIndex,
                now: now.addingTimeInterval(-300)
            )
            _ = try service.setMorphemeFamiliarity(
                kind: .root,
                morphemeId: rootUnlocked.allomorphId,
                familiarity: .mastered,
                now: now.addingTimeInterval(-300)
            )
            try service.recordMorphemeVisit(
                kind: .root,
                morphemeId: rootUnlocked.allomorphId,
                now: now.addingTimeInterval(-240)
            )
        }

        if let rootDue = pickRoot(preferredIds: ["spect", "dict", "scrib"], excluding: usedRoots) {
            usedRoots.insert(rootDue.allomorphId)
            _ = try service.setMorphemeFamiliarity(
                kind: .root,
                morphemeId: rootDue.allomorphId,
                familiarity: .unknown,
                now: now.addingTimeInterval(-600)
            )
        }

        // 2. Prefixes: learning, mastered, unknown (due)
        var usedPrefixes: Set<String> = []
        let primaryPrefix = pickAffix(from: prefixAtlas.allItems, preferredIds: ["pre_in", "pre_re"], excluding: usedPrefixes)
        if let p = primaryPrefix {
            usedPrefixes.insert(p.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: p.affixId, familiarity: .learning, now: now.addingTimeInterval(-180))
            try service.recordMorphemeVisit(kind: .prefix, morphemeId: p.affixId, now: now.addingTimeInterval(-90))
        }
        if let p = pickAffix(from: prefixAtlas.allItems, preferredIds: ["pre_re", "pre_con"], excluding: usedPrefixes) {
            usedPrefixes.insert(p.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: p.affixId, familiarity: .mastered, now: now.addingTimeInterval(-420))
        }
        if let p = pickAffix(from: prefixAtlas.allItems, preferredIds: ["pre_de", "pre_dis", "pre_ex"], excluding: usedPrefixes) {
            usedPrefixes.insert(p.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: p.affixId, familiarity: .unknown, now: now.addingTimeInterval(-540))
        }
        if let p = pickAffix(from: prefixAtlas.allItems, preferredIds: ["pre_pre", "pre_sub"], excluding: usedPrefixes) {
            usedPrefixes.insert(p.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .prefix, morphemeId: p.affixId, familiarity: .unknown, now: now.addingTimeInterval(-560))
        }

        // 3. Suffixes: mastered, learning, unknown (due)
        var usedSuffixes: Set<String> = []
        let primarySuffix = pickAffix(from: suffixAtlas.allItems, preferredIds: ["suf_tion", "suf_al"], excluding: usedSuffixes)
        if let s = primarySuffix {
            usedSuffixes.insert(s.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .suffix, morphemeId: s.affixId, familiarity: .mastered, now: now.addingTimeInterval(-200))
            try service.recordMorphemeVisit(kind: .suffix, morphemeId: s.affixId, now: now.addingTimeInterval(-150))
        }
        if let s = pickAffix(from: suffixAtlas.allItems, preferredIds: ["suf_al", "suf_ic", "suf_ive"], excluding: usedSuffixes) {
            usedSuffixes.insert(s.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .suffix, morphemeId: s.affixId, familiarity: .learning, now: now.addingTimeInterval(-480))
        }
        if let s = pickAffix(from: suffixAtlas.allItems, preferredIds: ["suf_ly", "suf_able", "suf_ity"], excluding: usedSuffixes) {
            usedSuffixes.insert(s.affixId)
            _ = try service.setMorphemeFamiliarity(kind: .suffix, morphemeId: s.affixId, familiarity: .unknown, now: now.addingTimeInterval(-620))
        }

        // 4. Unfinished Morpheme Quiz session (for instant resume & exit-confirm verification)
        var remainingQueue: [MorphemeIdentifier] = []
        for item in prefixAtlas.allItems.prefix(3) {
            remainingQueue.append(MorphemeIdentifier(kind: .prefix, morphemeId: item.affixId))
        }
        for item in suffixAtlas.allItems.prefix(2) {
            remainingQueue.append(MorphemeIdentifier(kind: .suffix, morphemeId: item.affixId))
        }
        for item in rootSnapshot.items.prefix(2) {
            remainingQueue.append(MorphemeIdentifier(kind: .root, morphemeId: item.allomorphId))
        }
        if !remainingQueue.isEmpty {
            _ = try service.saveUnfinishedMorphemeQuizSession(
                mode: .highFreqNew,
                scope: .all,
                totalCount: remainingQueue.count + 3,
                answeredCount: 3,
                correctCount: 2,
                remainingItems: remainingQueue,
                exitedAt: now
            )
        }

        // 5. Representative Vocab entries: morpheme-origin ("詞素庫 · <拼法>") + article-origin
        if let p = primaryPrefix,
           let detail = try service.morphemeAffixDetail(forAffixId: p.affixId) {
            for (idx, word) in detail.highFrequencyWords.prefix(2).enumerated() {
                _ = try service.collectWordFromAffixDetail(
                    lemma: word.lemma,
                    affixId: p.affixId,
                    now: now.addingTimeInterval(-3600)
                )
                // Set to learning/mastered so seeded vocab does not artificially inflate daily quiz due count
                _ = try service.setFamiliarity(
                    lemma: word.lemma,
                    familiarity: idx == 0 ? .learning : .mastered,
                    now: now.addingTimeInterval(-3600)
                )
            }
            if let thirdWord = detail.highFrequencyWords.dropFirst(2).first {
                _ = try service.collectActiveWord(
                    lemma: thirdWord.lemma,
                    displayForm: thirdWord.lemma,
                    origin: .article(articleId: phase32Article.id, focusIndex: 1),
                    now: now.addingTimeInterval(-3600)
                )
                _ = try service.setFamiliarity(
                    lemma: thirdWord.lemma,
                    familiarity: .mastered,
                    now: now.addingTimeInterval(-3600)
                )
            }
        }
        if let s = primarySuffix,
           let detail = try service.morphemeAffixDetail(forAffixId: s.affixId),
           let firstWord = detail.highFrequencyWords.first {
            _ = try service.collectWordFromAffixDetail(
                lemma: firstWord.lemma,
                affixId: s.affixId,
                now: now.addingTimeInterval(-3600)
            )
            _ = try service.setFamiliarity(
                lemma: firstWord.lemma,
                familiarity: .mastered,
                now: now.addingTimeInterval(-3600)
            )
        }
    }

    /// 僅於首次建立 3-3 測試文章時預埋快取，讓使用者一打開文章即可驗證：
    /// 專有名詞自動由 `"3-2"` 升版至 `"3-3"`，而片語（已為 `"7-4"`）與代詞（`"3-2"`）維持命中快取不重跑 AI。
    private static func seedPhase33LegacyCaches(article: Article, userDB: UserDatabase) throws {
        let now = Date()
        _ = try userDB.upsertProperNounDetectionCache(ArticleProperNounDetectionCache(
            articleId: article.id,
            decisionModel: ProperNounDetectionMode.geminiDecision1.rawValue,
            detected: [DetectedProperNoun(term: "Transformer", unitIndices: [2])],
            cacheVersion: AICacheVersion.legacyBaseline,
            updatedAt: now,
            lang: article.lang
        ))

        let lastUnitIndex = max(0, article.focusUnits.count - 1)
        _ = try userDB.upsertPhraseScanChunk(ArticlePhraseScanChunk(
            articleId: article.id,
            chunkStartIndex: 0,
            chunkEndIndex: lastUnitIndex,
            phrases: [],
            provider: AIProviderKind.google.rawValue,
            modelId: sandboxModel.modelId,
            cacheVersion: AICacheVersion.phraseTarget,
            updatedAt: now,
            lang: article.lang
        ))

        let coref = DevSandboxFixture.Phase33Article.legacySeededCoreference
        _ = try userDB.upsertCoreferenceResolution(CoreferenceResolution(
            articleId: article.id,
            focusIndex: coref.unitIndex,
            tokenIndex: coref.wordIndex,
            pronounWord: "which",
            kind: CoreferenceTargetKind(rawValue: coref.kind) ?? .span,
            targetFocusIndex: coref.targetUnitIndex,
            targetWordPositions: coref.targetWordPositions,
            targetText: coref.targetText,
            summaryZh: coref.summaryZh,
            provider: AIProviderKind.google.rawValue,
            modelId: sandboxModel.modelId,
            cacheVersion: AICacheVersion.legacyBaseline,
            updatedAt: now,
            lang: article.lang
        ))
    }
}

/// 依 prompt 內容回傳固定腳本答案的假 Gemini 傳輸層。不連網、不需要 API 金鑰。
final class DevSandboxScriptedTransport: AIHTTPTransport, @unchecked Sendable {
    private let latencyNanoseconds: UInt64
    private let lock = NSLock()
    private var _log: [String] = []

    init(latencyNanoseconds: UInt64) {
        self.latencyNanoseconds = latencyNanoseconds
    }

    var requestLog: [String] { lock.withLock { _log } }

    func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        if latencyNanoseconds > 0 { try await Task.sleep(nanoseconds: latencyNanoseconds) }
        try Task.checkCancellation()

        let urlStr = request.url?.absoluteString ?? ""
        if request.httpMethod?.uppercased() == "GET", urlStr.contains("/models") {
            let (kind, data) = Self.modelsListResponse(for: urlStr)
            record(kind)
            return AIHTTPResponse(statusCode: 200, data: data)
        }

        if urlStr.hasSuffix("/v1beta/decisions") {
            let data = Self.nativeDecisionsResponse(for: request)
            record("proper-noun-detect")
            return AIHTTPResponse(statusCode: 200, data: data)
        }

        let prompt = Self.flattenedPrompt(from: request)
        guard let (kind, answer) = Self.answer(for: prompt) else {
            record("unhandled")
            return AIHTTPResponse(statusCode: 400, data: Data())
        }
        record(kind)
        return AIHTTPResponse(statusCode: 200, data: Self.geminiEnvelope(text: answer))
    }

    private func record(_ entry: String) {
        lock.withLock { _log.append(entry) }
        if ProcessInfo.processInfo.environment["READING_SANDBOX_VERBOSE"] == "1" {
            FileHandle.standardError.write(Data("[dev-sandbox-ai] \(entry)\n".utf8))
        }
    }

    // MARK: - Request decoding

    static func flattenedPrompt(from request: URLRequest) -> String {
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) else { return "" }
        var strings: [String] = []
        func walk(_ node: Any) {
            if let s = node as? String { strings.append(s) }
            else if let arr = node as? [Any] { arr.forEach(walk) }
            else if let dict = node as? [String: Any] { dict.keys.sorted().forEach { walk(dict[$0]!) } }
        }
        walk(json)
        return strings.joined(separator: "\n")
    }

    static func geminiEnvelope(text: String) -> Data {
        let payload: [String: Any] = [
            "candidates": [["content": ["parts": [["text": text]]]]],
            "usageMetadata": ["totalTokenCount": 120]
        ]
        return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
    }

    static func jsonString(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    static func modelsListResponse(for urlString: String) -> (kind: String, data: Data) {
        if urlString.contains("generativelanguage.googleapis.com") {
            if urlString.contains("pageToken=sandbox-page-2") {
                let page2: [String: Any] = [
                    "models": [
                        [
                            "name": "models/gemini-decision-2",
                            "displayName": "Gemini Decision 2",
                            "inputTokenLimit": 262_144,
                            "supportedGenerationMethods": ["decisions"]
                        ],
                        [
                            "name": "models/gemini-decision-1",
                            "displayName": "Gemini Decision 1",
                            "inputTokenLimit": 131_072,
                            "supportedGenerationMethods": ["createDecision"]
                        ],
                        [
                            "name": "models/gemma-3-27b-it",
                            "displayName": "Gemma 3 27B IT",
                            "inputTokenLimit": 131_072,
                            "supportedGenerationMethods": ["generateContent"]
                        ]
                    ]
                ]
                return ("list-models(google:p2)", (try? JSONSerialization.data(withJSONObject: page2)) ?? Data())
            } else {
                let page1: [String: Any] = [
                    "models": [
                        [
                            "name": "models/sandbox-scripted-model",
                            "displayName": "Sandbox Scripted Model",
                            "inputTokenLimit": 8_192,
                            "supportedGenerationMethods": ["generateContent"]
                        ],
                        [
                            "name": "models/gemini-2.5-flash",
                            "displayName": "Gemini 2.5 Flash",
                            "inputTokenLimit": 1_048_576,
                            "supportedGenerationMethods": ["generateContent"]
                        ],
                        [
                            "name": "models/gemini-2.5-flash-lite",
                            "displayName": "Gemini 2.5 Flash Lite",
                            "inputTokenLimit": 1_048_576,
                            "supportedGenerationMethods": ["generateContent"]
                        ]
                    ],
                    "nextPageToken": "sandbox-page-2"
                ]
                return ("list-models(google:p1)", (try? JSONSerialization.data(withJSONObject: page1)) ?? Data())
            }
        }
        let openAIStyle: [String: Any] = [
            "data": [
                ["id": "gpt-4.1-mini", "context_window": 1_048_576],
                ["id": "gpt-4.1-nano", "context_window": 1_048_576]
            ]
        ]
        return ("list-models(other)", (try? JSONSerialization.data(withJSONObject: openAIStyle)) ?? Data())
    }

    static func nativeDecisionsResponse(for request: URLRequest) -> Data {
        let approvedSet = Set(DevSandboxFixture.allApprovedProperNouns.map { $0.lowercased() })
        guard let body = request.httpBody,
              let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let questions = root["questions"] as? [String: [String: Any]] else {
            return Data(#"{"answers":{},"usage":{"total_input_tokens":0,"total_output_tokens":0,"total_tokens":0}}"#.utf8)
        }
        var answers: [String: [String: Any]] = [:]
        for (qId, qBody) in questions {
            let instructions = (qBody["instructions"] as? String ?? "").lowercased()
            let matched = approvedSet.contains { term in
                instructions.contains("\"\(term)\"")
            }
            let prob: Double = matched ? 0.98 : 0.02
            answers[qId] = [
                "type": "noul",
                "noul": prob,
                "confidence": 0.98
            ]
        }
        let payload: [String: Any] = [
            "answers": answers,
            "usage": [
                "total_input_tokens": 120,
                "total_output_tokens": 0,
                "total_tokens": 120
            ]
        ]
        return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
    }

    // MARK: - Scripted answers

    static func answer(for prompt: String) -> (kind: String, text: String)? {
        typealias F = DevSandboxFixture

        if prompt.contains("phrase and idiom detector") {
            if prompt.contains(F.Phase33Article.title) {
                return ("phrase-scan(3-3)", jsonString(["phrases": []]))
            }
            let items: [[String: Any]] = F.Phase32Article.phrases.compactMap { phrase in
                guard phrase.unitIndex >= 0 && phrase.unitIndex < F.Phase32Article.units.count else { return nil }
                let words = WordTokenizer.tokenize(F.Phase32Article.units[phrase.unitIndex].en).filter(\.isWord)
                let posSegments = PhraseNormalizer.contiguousPositionSegments(for: phrase.wordPositions)
                let textSegments = posSegments.compactMap { seg -> String? in
                    let pieces = seg.compactMap { ($0 >= 0 && $0 < words.count) ? words[$0].text : nil }
                    return pieces.isEmpty ? nil : pieces.joined(separator: " ")
                }
                guard !textSegments.isEmpty else { return nil }
                if phrase.isDiscontinuous || textSegments.count > 1 {
                    return ["focus_index": phrase.unitIndex, "segments": textSegments, "lemma": phrase.lemma]
                }
                return ["focus_index": phrase.unitIndex, "text": textSegments[0], "lemma": phrase.lemma]
            }
            return ("phrase-scan(7-4)", jsonString(["phrases": items]))
        }

        if prompt.contains("coreference resolver") {
            guard let (focus, word) = firstIntPair(in: prompt, pattern: #"focus_index: (\d+), word_index: (\d+)"#) else {
                return ("coref(none)", #"{"kind":"none"}"#)
            }
            let pool = prompt.contains(F.Phase33Article.title)
                ? [F.Phase33Article.legacySeededCoreference]
                : F.Phase32Article.coreferences
            guard let hit = pool.first(where: { $0.unitIndex == focus && $0.wordIndex == word }) else {
                return ("coref(none)", #"{"kind":"none"}"#)
            }
            let obj: [String: Any] = [
                "kind": hit.kind,
                "target_focus_index": hit.targetUnitIndex,
                "target_word_positions": hit.targetWordPositions,
                "target_text": hit.targetText,
                "summary_zh": hit.summaryZh
            ]
            return ("coref \(focus):\(word)", jsonString(obj))
        }

        if prompt.contains("proper-noun classifier") {
            let lowerPrompt = prompt.lowercased()
            let approved = F.allApprovedProperNouns.filter { lowerPrompt.contains($0.lowercased()) }
            return ("proper-noun-detect", jsonString(["proper_nouns": approved]))
        }

        if prompt.contains("concise encyclopedia assistant") {
            let properLine = prompt.split(separator: "\n")
                .first(where: { $0.hasPrefix("Proper Noun:") })
                .map { String($0.dropFirst("Proper Noun:".count)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""
            if let note = F.properNounNotes[properLine] {
                return ("proper-noun-note", note)
            }
            return ("proper-noun-note", "（開發沙盒）此專有名詞的領域簡短說明。")
        }

        if prompt.contains("lexicographer") {
            let termLine = prompt.split(separator: "\n").first(where: { $0.hasPrefix("Term:") }).map(String.init) ?? ""
            let phrase = F.allPhrases
                .sorted { $0.lemma.count > $1.lemma.count }
                .first { termLine.lowercased().contains($0.lemma) }
            if let phrase {
                let obj: [String: Any] = [
                    "primary_pos": phrase.pos,
                    "definitions": [["pos": phrase.pos, "zh": phrase.defZh, "en": phrase.defEn]],
                    "examples": [["en": phrase.exampleEn, "zh": phrase.exampleZh]]
                ]
                return ("dict-backfill phrase", jsonString(obj))
            }
            let obj: [String: Any] = [
                "primary_pos": "名",
                "definitions": [["pos": "名", "zh": "（開發沙盒假資料）此詞未收錄於沙盒腳本", "en": "sandbox placeholder"]],
                "examples": []
            ]
            return ("dict-backfill word", jsonString(obj))
        }

        if prompt.contains("contextual dictionary assistant") {
            let targetLine = prompt.split(separator: "\n").first(where: { $0.hasPrefix("Target Word:") }).map(String.init)?.lowercased() ?? ""
            if let phrase = F.allPhrases.sorted(by: { $0.lemma.count > $1.lemma.count }).first(where: { targetLine.contains($0.lemma) }) {
                return ("word-sense phrase", jsonString(["pos": phrase.pos, "sense": phrase.senseZh]))
            }
            return ("word-sense", jsonString(["pos": "名", "sense": "（開發沙盒）語境釋義示意"]))
        }

        if prompt.contains("reading translator") {
            let marker = "Target Sentence: "
            if let range = prompt.range(of: marker) {
                let sentence = prompt[range.upperBound...].prefix(while: { $0 != "\n" })
                    .trimmingCharacters(in: .whitespaces)
                if let unit = F.allUnits.first(where: { $0.en == sentence }) {
                    return ("translate", unit.zh)
                }
            }
            return ("translate(fallback)", "（開發沙盒）此句不在腳本內，無預設翻譯。")
        }

        return nil
    }

    private static func firstIntPair(in text: String, pattern: String) -> (Int, Int)? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges == 3,
              let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text),
              let a = Int(text[r1]), let b = Int(text[r2]) else { return nil }
        return (a, b)
    }
}
