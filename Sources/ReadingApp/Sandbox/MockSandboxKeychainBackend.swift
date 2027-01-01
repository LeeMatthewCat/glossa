import AppKit
import Foundation
import ReadingCore
import Security

/// 開發沙盒專用的離線假鑰匙圈後端（Phase 7-5.5 互動體驗模式）。
/// 全程在記憶體運作、絕不讀寫 macOS 真正的鑰匙圈；需要互動授權時會跳出原生系統風格視窗，
/// 讓開發者親手點選「永遠允許」、「允許」或「拒絕」，完整體驗同步引導畫面與退路視窗。
final class MockSandboxKeychainBackend: KeychainBackend, @unchecked Sendable {
    enum PromptChoice: Equatable, Sendable {
        case alwaysAllow
        case allowOnce
        case deny
    }

    typealias PromptHandler = @Sendable (_ attemptNumber: Int) -> PromptChoice

    private struct ItemKey: Hashable {
        let service: String
        let account: String
    }

    private let lock = NSLock()
    private var storage: [ItemKey: Data] = [:]
    private var permanentlyAllowed: Bool
    private var promptCount: Int = 0
    private let promptHandler: PromptHandler

    init(
        initialKeys: [AIProviderKind: String] = [.google: "SANDBOX-FAKE-KEY"],
        serviceName: String = KeychainAPIKeyStore.defaultServiceName,
        initiallyPermanentlyAllowed: Bool = false,
        promptHandler: @escaping PromptHandler = MockSandboxKeychainBackend.defaultPromptHandler
    ) {
        self.permanentlyAllowed = initiallyPermanentlyAllowed
        self.promptHandler = promptHandler
        if !initialKeys.isEmpty {
            let raw = Dictionary(uniqueKeysWithValues: initialKeys.map { ($0.key.rawValue, $0.value) })
            if let data = try? JSONEncoder().encode(raw) {
                self.storage[ItemKey(service: serviceName, account: KeychainAPIKeyStore.consolidatedAccount)] = data
            }
        }
    }

    func itemExists(service: String, account: String) -> Bool {
        lock.withLock { storage[ItemKey(service: service, account: account)] != nil }
    }

    func readItem(service: String, account: String, allowUserInteraction: Bool) -> KeychainReadOutcome {
        let (data, alreadyPermanent) = lock.withLock {
            (storage[ItemKey(service: service, account: account)], permanentlyAllowed)
        }
        guard let data else {
            return KeychainReadOutcome(result: .notFound, requiredUserInteraction: false)
        }
        if alreadyPermanent {
            return KeychainReadOutcome(result: .found(data), requiredUserInteraction: false)
        }
        if !allowUserInteraction {
            return KeychainReadOutcome(
                result: .authFailed(status: errSecInteractionNotAllowed),
                requiredUserInteraction: false
            )
        }

        let attemptNumber = lock.withLock { () -> Int in
            promptCount += 1
            return promptCount
        }

        let choice = promptHandler(attemptNumber)
        switch choice {
        case .alwaysAllow:
            lock.withLock { permanentlyAllowed = true }
            return KeychainReadOutcome(result: .found(data), requiredUserInteraction: true)
        case .allowOnce:
            return KeychainReadOutcome(result: .found(data), requiredUserInteraction: true)
        case .deny:
            return KeychainReadOutcome(
                result: .authFailed(status: errSecUserCanceled),
                requiredUserInteraction: true
            )
        }
    }

    func writeItem(service: String, account: String, label: String, data: Data) -> OSStatus {
        lock.withLock {
            storage[ItemKey(service: service, account: account)] = data
            permanentlyAllowed = true
        }
        return errSecSuccess
    }

    func deleteItem(service: String, account: String) -> OSStatus {
        lock.withLock {
            storage.removeValue(forKey: ItemKey(service: service, account: account))
        }
        return errSecSuccess
    }

    // MARK: - Interactive Mock OS Dialog

    static func defaultPromptHandler(attemptNumber: Int) -> PromptChoice {
        defaultPromptHandler(attemptNumber: attemptNumber, timeoutSeconds: 120)
    }

    static func defaultPromptHandler(attemptNumber: Int, timeoutSeconds: TimeInterval) -> PromptChoice {
        // 測試環境硬保護：絕不觸碰 NSApp 或彈出系統對話窗
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .deny
        }
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                Self.runAlertOnMainActor(attemptNumber: attemptNumber)
            }
        }
        if Task.isCancelled {
            return .deny
        }

        let box = ChoiceBox()
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            if box.isAborted {
                semaphore.signal()
                return
            }
            guard NSApp != nil && NSApp.isRunning else {
                box.finish(choice: .deny)
                semaphore.signal()
                return
            }
            box.markPresenting()
            let choice = Self.runAlertOnMainActor(attemptNumber: attemptNumber)
            box.finish(choice: choice)
            semaphore.signal()
        }

        let deadline = Date().addingTimeInterval(max(0, timeoutSeconds))
        while true {
            if semaphore.wait(timeout: .now() + .milliseconds(100)) == .success {
                return box.currentChoice
            }
            if Task.isCancelled || Date() >= deadline {
                let shouldAbortModal = box.markAborted()
                if shouldAbortModal {
                    DispatchQueue.main.async {
                        NSApp.abortModal()
                    }
                }
                return .deny
            }
        }
    }

    private final class ChoiceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var choice: PromptChoice = .deny
        private var aborted = false
        private var isPresentingModal = false

        var isAborted: Bool {
            lock.withLock { aborted }
        }

        var currentChoice: PromptChoice {
            lock.withLock { choice }
        }

        func markPresenting() {
            lock.withLock { isPresentingModal = true }
        }

        func finish(choice: PromptChoice) {
            lock.withLock {
                self.choice = choice
                self.isPresentingModal = false
            }
        }

        func markAborted() -> Bool {
            lock.withLock {
                aborted = true
                return isPresentingModal
            }
        }
    }

    @MainActor
    private static func runAlertOnMainActor(attemptNumber: Int) -> PromptChoice {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Glossa 想要使用儲存在您鑰匙圈中的機密資訊「API Key」。（沙盒模擬 #\(attemptNumber)）"
        alert.informativeText = "這只是開發沙盒模擬視窗，不會動到你電腦真正的鑰匙圈。請點選下方按鈕測試不同授權結果："
        // Button order matches macOS Keychain feel: 永遠允許 / 允許 / 拒絕
        alert.addButton(withTitle: "永遠允許")
        alert.addButton(withTitle: "允許")
        alert.addButton(withTitle: "拒絕")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            return .alwaysAllow
        case .alertSecondButtonReturn:
            return .allowOnce
        default:
            return .deny
        }
    }
}
