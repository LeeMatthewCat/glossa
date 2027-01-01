import Foundation
import ReadingCore
import Security
import XCTest
@testable import ReadingApp

final class MockSandboxKeychainBackendTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    private final class AttemptRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _attempts: [Int] = []
        private let choice: MockSandboxKeychainBackend.PromptChoice

        init(choice: MockSandboxKeychainBackend.PromptChoice) {
            self.choice = choice
        }

        var attempts: [Int] {
            lock.withLock { _attempts }
        }

        func handle(_ attemptNumber: Int) -> MockSandboxKeychainBackend.PromptChoice {
            lock.withLock { _attempts.append(attemptNumber) }
            return choice
        }
    }

    private final class CallbackFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var _fired = false

        var fired: Bool {
            lock.withLock { _fired }
        }

        func markFired() {
            lock.withLock { _fired = true }
        }
    }

    private func decodeKeys(_ data: Data) throws -> [String: String] {
        try JSONDecoder().decode([String: String].self, from: data)
    }

    func testUnauthorizedNonInteractiveReadReturnsInteractionNotAllowedWithoutPrompting() {
        let recorder = AttemptRecorder(choice: .allowOnce)
        let service = DevSandbox.sandboxKeychainServiceName
        let account = KeychainAPIKeyStore.consolidatedAccount
        let backend = MockSandboxKeychainBackend(
            initialKeys: [.google: "SANDBOX-FAKE-KEY"],
            serviceName: service,
            initiallyPermanentlyAllowed: false,
            promptHandler: { recorder.handle($0) }
        )

        XCTAssertTrue(backend.itemExists(service: service, account: account))
        let outcome = backend.readItem(service: service, account: account, allowUserInteraction: false)
        XCTAssertEqual(outcome.result, .authFailed(status: errSecInteractionNotAllowed))
        XCTAssertFalse(outcome.requiredUserInteraction)
        XCTAssertTrue(recorder.attempts.isEmpty)
    }

    func testInteractiveAllowOnceReturnsDataOnceAndRequiresInteractionAgain() throws {
        let recorder = AttemptRecorder(choice: .allowOnce)
        let service = DevSandbox.sandboxKeychainServiceName
        let account = KeychainAPIKeyStore.consolidatedAccount
        let backend = MockSandboxKeychainBackend(
            initialKeys: [.google: "SANDBOX-FAKE-KEY"],
            serviceName: service,
            initiallyPermanentlyAllowed: false,
            promptHandler: { recorder.handle($0) }
        )

        let first = backend.readItem(service: service, account: account, allowUserInteraction: true)
        guard case .found(let firstData) = first.result else {
            return XCTFail("預期允許一次成功讀到資料，實際為 \(first.result)")
        }
        XCTAssertEqual(try decodeKeys(firstData)["google"], "SANDBOX-FAKE-KEY")
        XCTAssertTrue(first.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])

        let silent = backend.readItem(service: service, account: account, allowUserInteraction: false)
        XCTAssertEqual(silent.result, .authFailed(status: errSecInteractionNotAllowed))
        XCTAssertFalse(silent.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])

        let second = backend.readItem(service: service, account: account, allowUserInteraction: true)
        guard case .found(let secondData) = second.result else {
            return XCTFail("預期第二次允許一次仍成功讀到資料，實際為 \(second.result)")
        }
        XCTAssertEqual(try decodeKeys(secondData)["google"], "SANDBOX-FAKE-KEY")
        XCTAssertTrue(second.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1, 2])
    }

    func testInteractiveAlwaysAllowGrantsPermanentSilentAccessAfterFirstPrompt() throws {
        let recorder = AttemptRecorder(choice: .alwaysAllow)
        let service = DevSandbox.sandboxKeychainServiceName
        let account = KeychainAPIKeyStore.consolidatedAccount
        let backend = MockSandboxKeychainBackend(
            initialKeys: [.google: "SANDBOX-FAKE-KEY"],
            serviceName: service,
            initiallyPermanentlyAllowed: false,
            promptHandler: { recorder.handle($0) }
        )

        let first = backend.readItem(service: service, account: account, allowUserInteraction: true)
        guard case .found(let firstData) = first.result else {
            return XCTFail("預期永遠允許成功讀到資料，實際為 \(first.result)")
        }
        XCTAssertEqual(try decodeKeys(firstData)["google"], "SANDBOX-FAKE-KEY")
        XCTAssertTrue(first.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])

        let silent = backend.readItem(service: service, account: account, allowUserInteraction: false)
        guard case .found(let silentData) = silent.result else {
            return XCTFail("永遠允許後非互動讀取應成功，實際為 \(silent.result)")
        }
        XCTAssertEqual(try decodeKeys(silentData)["google"], "SANDBOX-FAKE-KEY")
        XCTAssertFalse(silent.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])

        let interactiveAgain = backend.readItem(service: service, account: account, allowUserInteraction: true)
        guard case .found(let againData) = interactiveAgain.result else {
            return XCTFail("永遠允許後互動讀取應靜默成功，實際為 \(interactiveAgain.result)")
        }
        XCTAssertEqual(try decodeKeys(againData)["google"], "SANDBOX-FAKE-KEY")
        XCTAssertFalse(interactiveAgain.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])
    }

    func testInteractiveDenyReturnsUserCanceledAndDoesNotUnlock() {
        let recorder = AttemptRecorder(choice: .deny)
        let service = DevSandbox.sandboxKeychainServiceName
        let account = KeychainAPIKeyStore.consolidatedAccount
        let backend = MockSandboxKeychainBackend(
            initialKeys: [.google: "SANDBOX-FAKE-KEY"],
            serviceName: service,
            initiallyPermanentlyAllowed: false,
            promptHandler: { recorder.handle($0) }
        )

        let denied = backend.readItem(service: service, account: account, allowUserInteraction: true)
        XCTAssertEqual(denied.result, .authFailed(status: errSecUserCanceled))
        XCTAssertTrue(denied.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])

        let silent = backend.readItem(service: service, account: account, allowUserInteraction: false)
        XCTAssertEqual(silent.result, .authFailed(status: errSecInteractionNotAllowed))
        XCTAssertFalse(silent.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])
    }

    func testWriteAndDeleteUpdateStorageAndPermanentPermissionState() {
        let recorder = AttemptRecorder(choice: .deny)
        let service = DevSandbox.sandboxKeychainServiceName
        let account = KeychainAPIKeyStore.consolidatedAccount
        let backend = MockSandboxKeychainBackend(
            initialKeys: [:],
            serviceName: service,
            initiallyPermanentlyAllowed: false,
            promptHandler: { recorder.handle($0) }
        )

        XCTAssertFalse(backend.itemExists(service: service, account: account))
        XCTAssertEqual(backend.readItem(service: service, account: account, allowUserInteraction: false).result, .notFound)
        XCTAssertEqual(backend.readItem(service: service, account: account, allowUserInteraction: true).result, .notFound)
        XCTAssertTrue(recorder.attempts.isEmpty)

        let payload = Data("{\"google\":\"NEW-KEY\"}".utf8)
        XCTAssertEqual(backend.writeItem(service: service, account: account, label: "API Key", data: payload), errSecSuccess)
        XCTAssertTrue(backend.itemExists(service: service, account: account))
        let afterWrite = backend.readItem(service: service, account: account, allowUserInteraction: false)
        XCTAssertEqual(afterWrite.result, .found(payload))
        XCTAssertFalse(afterWrite.requiredUserInteraction)

        XCTAssertEqual(backend.deleteItem(service: service, account: account), errSecSuccess)
        XCTAssertFalse(backend.itemExists(service: service, account: account))
        XCTAssertEqual(backend.readItem(service: service, account: account, allowUserInteraction: false).result, .notFound)
    }

    func testBackgroundThreadInteractiveReadWithInjectedHandlerNeverDeadlocksAndDefaultHandlerIsSafeInTests() async {
        let recorder = AttemptRecorder(choice: .allowOnce)
        let service = DevSandbox.sandboxKeychainServiceName
        let account = KeychainAPIKeyStore.consolidatedAccount
        let backend = MockSandboxKeychainBackend(
            initialKeys: [.google: "SANDBOX-FAKE-KEY"],
            serviceName: service,
            initiallyPermanentlyAllowed: false,
            promptHandler: { recorder.handle($0) }
        )

        let detachedOutcome = await Task.detached {
            backend.readItem(service: service, account: account, allowUserInteraction: true)
        }.value
        guard case .found = detachedOutcome.result else {
            return XCTFail("預期背景互動讀取正常完成，實際為 \(detachedOutcome.result)")
        }
        XCTAssertTrue(detachedOutcome.requiredUserInteraction)
        XCTAssertEqual(recorder.attempts, [1])

        // 測試環境下預設彈窗處理函式必須立即安全退回 .deny，不可觸發真實系統視窗
        XCTAssertEqual(MockSandboxKeychainBackend.defaultPromptHandler(attemptNumber: 1), .deny)
    }

    func testDevSandboxMockKeychainFlagsAndCorruptedEncryptedFileMode() throws {
        XCTAssertFalse(DevSandbox.isMockKeychainRequested(environment: [:], arguments: ["ReadingApp"]))
        XCTAssertTrue(DevSandbox.isMockKeychainRequested(
            environment: ["READING_SANDBOX_MOCK_KEYCHAIN": "1"],
            arguments: ["ReadingApp"]
        ))
        XCTAssertTrue(DevSandbox.isMockKeychainRequested(
            environment: [:],
            arguments: ["ReadingApp", "--mock-keychain"]
        ))
        XCTAssertFalse(DevSandbox.isMockKeychainRequested(
            environment: ["READING_SANDBOX_MOCK_KEYCHAIN": "0"],
            arguments: ["ReadingApp"]
        ))

        XCTAssertFalse(DevSandbox.isMockKeychainCorruptRequested(environment: [:], arguments: ["ReadingApp"]))
        XCTAssertTrue(DevSandbox.isMockKeychainCorruptRequested(
            environment: ["READING_SANDBOX_MOCK_KEYCHAIN_CORRUPT": "1"],
            arguments: ["ReadingApp"]
        ))
        XCTAssertTrue(DevSandbox.isMockKeychainCorruptRequested(
            environment: [:],
            arguments: ["ReadingApp", "--mock-keychain-corrupt"]
        ))
        XCTAssertNil(DevSandbox.resolvedMockKeychainMode(environment: [:], arguments: ["ReadingApp"]))
        XCTAssertEqual(
            DevSandbox.resolvedMockKeychainMode(environment: [:], arguments: ["--mock-keychain"]),
            .interactivePrompt
        )
        XCTAssertEqual(
            DevSandbox.resolvedMockKeychainMode(environment: [:], arguments: ["--mock-keychain", "--mock-keychain-corrupt"]),
            .corruptedLocalFile
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-mock-keychain-sandbox-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let encFileURL = tempDir.appendingPathComponent(DevSandbox.sandboxEncryptedKeyFileName)
        let callbackFlag = CallbackFlag()
        let corruptStore = DevSandbox.makeMockDualKeyStore(
            mode: .corruptedLocalFile,
            directory: tempDir,
            currentAppVersion: "0.1.0",
            promptHandler: { _ in .deny }
        )
        corruptStore.setOnLocalFileDecryptionFailed { callbackFlag.markFired() }
        XCTAssertEqual(corruptStore.currentMode, .localEncryptedFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: encFileURL.path))
        XCTAssertFalse(corruptStore.keychainStore.hasAnyItemMetadata())
        XCTAssertThrowsError(try corruptStore.apiKey(for: .google)) { error in
            guard case .localFileDecryptionFailed = error as? APIKeyStorageError else {
                return XCTFail("預期 .localFileDecryptionFailed，實際為 \(error)")
            }
        }
        XCTAssertTrue(callbackFlag.fired)

        let interactiveStore = DevSandbox.makeMockDualKeyStore(
            mode: .interactivePrompt,
            directory: tempDir,
            currentAppVersion: "0.1.0",
            promptHandler: { _ in .alwaysAllow }
        )
        XCTAssertEqual(interactiveStore.currentMode, .keychain)
        XCTAssertFalse(FileManager.default.fileExists(atPath: encFileURL.path))
        XCTAssertTrue(interactiveStore.requiresDeferredInteractiveUnlock)
        XCTAssertTrue(interactiveStore.keychainStore.probeRequiresInteractiveAuthorization())
        XCTAssertEqual(try interactiveStore.apiKey(for: .google), "SANDBOX-FAKE-KEY")
        XCTAssertFalse(interactiveStore.keychainStore.probeRequiresInteractiveAuthorization())

        let sandboxScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh"), encoding: .utf8)
        XCTAssertTrue(sandboxScript.contains("--mock-keychain"))
        XCTAssertTrue(sandboxScript.contains("READING_SANDBOX_MOCK_KEYCHAIN=1"))
        XCTAssertTrue(sandboxScript.contains("--mock-keychain-corrupt"))
        XCTAssertTrue(sandboxScript.contains("READING_SANDBOX_MOCK_KEYCHAIN_CORRUPT=1"))
    }

    func testSkipSwiftBuildFlagEmitsWarningAndRejectsMissingBinary() throws {
        let commonScriptURL = repoRoot.appendingPathComponent("scripts/app-bundle-common.sh")
        let packageScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/package-mac-app.sh"), encoding: .utf8)
        let sandboxScript = try String(contentsOf: repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh"), encoding: .utf8)
        XCTAssertTrue(packageScript.contains("build_reading_app_if_needed"))
        XCTAssertTrue(sandboxScript.contains("build_reading_app_if_needed"))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-skip-build-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fakeBinary = tempDir.appendingPathComponent("ReadingApp")
        try "#!/usr/bin/env bash\nexit 0\n".write(to: fakeBinary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeBinary.path)

        let okResult = try runShell(
            command: #"source "$1"; SKIP_SWIFT_BUILD=1 build_reading_app_if_needed "$2""#,
            arguments: [commonScriptURL.path, fakeBinary.path]
        )
        XCTAssertEqual(okResult.status, 0, okResult.stderr)
        XCTAssertTrue(okResult.stderr.contains("SKIP_SWIFT_BUILD=1"), okResult.stderr)
        XCTAssertTrue(okResult.stderr.contains("警告"), okResult.stderr)

        let missingBinary = tempDir.appendingPathComponent("MissingReadingApp")
        let failResult = try runShell(
            command: #"source "$1"; SKIP_SWIFT_BUILD=1 build_reading_app_if_needed "$2""#,
            arguments: [commonScriptURL.path, missingBinary.path]
        )
        XCTAssertNotEqual(failResult.status, 0)
        XCTAssertTrue(failResult.stderr.contains("找不到既有可執行檔"), failResult.stderr)
    }

    private func runShell(command: String, arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["bash", "-c", command, "bash"] + arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()
        let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (process.terminationStatus, out, err)
    }
}
