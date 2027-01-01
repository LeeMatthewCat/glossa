import AppKit
import Foundation
import ReadingCore
import Security

/// 開發沙盒專用的離線假鑰匙圈後端（Phase 7-5.5 互動體驗模式）。
/// 全程在記憶體運作、絕不讀寫 macOS 真正的鑰匙圈；需要互動授權時會跳出原生系統風格視窗，
/// 讓開發者親手點選「永遠允許」、「允許」或「拒絕」，完整體驗同步引導畫面與退路視窗。
final class MockSandboxKeychainBackend: KeychainBackend, @unchecked Sendable {
    private struct ItemKey: Hashable {
        let service: String
        let account: String
    }

    private let lock = NSLock()
    private var storage: [ItemKey: Data] = [:]
    private var permanentlyAllowed: Bool
    private var promptCount: Int = 0

    init(
        initialKeys: [AIProviderKind: String] = [.google: "SANDBOX-FAKE-KEY"],
        serviceName: String = KeychainAPIKeyStore.defaultServiceName,
        initiallyPermanentlyAllowed: Bool = false
    ) {
        self.permanentlyAllowed = initiallyPermanentlyAllowed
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

        let choice = presentMockKeychainAlert(attemptNumber: attemptNumber)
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

    private enum PromptChoice {
        case alwaysAllow
        case allowOnce
        case deny
    }

    private func presentMockKeychainAlert(attemptNumber: Int) -> PromptChoice {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                Self.runAlertOnMainActor(attemptNumber: attemptNumber)
            }
        }
        let box = ChoiceBox()
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            box.choice = Self.runAlertOnMainActor(attemptNumber: attemptNumber)
            semaphore.signal()
        }
        semaphore.wait()
        return box.choice
    }

    private final class ChoiceBox: @unchecked Sendable {
        var choice: PromptChoice = .deny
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
