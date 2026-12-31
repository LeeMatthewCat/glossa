import Foundation
import Security
import XCTest
@testable import ReadingApp

final class SystemKeychainBackendConcurrencyTests: XCTestCase {
    private final class SimulatedSecurityState: @unchecked Sendable {
        private let lock = NSLock()
        private var _userInteractionAllowed: Bool
        private var _setHistory: [Bool] = []
        private var _activeInteractiveCount = 0
        private var _falseSetCountDuringInteractive = 0
        private var _silentCopyMatchingCallsDuringInteractive = 0
        private var _silentSawAllowedFlags: [Bool] = []
        private var _interactiveSawAllowedFlags: [Bool] = []
        private var _events: [String] = []

        init(initialAllowed: Bool = true) {
            _userInteractionAllowed = initialAllowed
        }

        var userInteractionAllowed: Bool {
            lock.withLock { _userInteractionAllowed }
        }

        var setHistory: [Bool] {
            lock.withLock { _setHistory }
        }

        var falseSetCountDuringInteractive: Int {
            lock.withLock { _falseSetCountDuringInteractive }
        }

        var silentCopyMatchingCallsDuringInteractive: Int {
            lock.withLock { _silentCopyMatchingCallsDuringInteractive }
        }

        var silentSawAllowedFlags: [Bool] {
            lock.withLock { _silentSawAllowedFlags }
        }

        var interactiveSawAllowedFlags: [Bool] {
            lock.withLock { _interactiveSawAllowedFlags }
        }

        var events: [String] {
            lock.withLock { _events }
        }

        func setAllowed(_ allowed: Bool) {
            lock.withLock {
                _userInteractionAllowed = allowed
                _setHistory.append(allowed)
                _events.append("set(\(allowed))")
                if !allowed && _activeInteractiveCount > 0 {
                    _falseSetCountDuringInteractive += 1
                }
            }
        }

        func beginInteractiveCopy() {
            lock.withLock {
                _activeInteractiveCount += 1
                _interactiveSawAllowedFlags.append(_userInteractionAllowed)
                _events.append("interactiveStart(\(_userInteractionAllowed))")
            }
        }

        func endInteractiveCopy() {
            lock.withLock {
                _activeInteractiveCount -= 1
                _events.append("interactiveEnd")
            }
        }

        func recordSilentCopy() {
            lock.withLock {
                _silentSawAllowedFlags.append(_userInteractionAllowed)
                _events.append("silent(\(_userInteractionAllowed))")
                if _activeInteractiveCount > 0 {
                    _silentCopyMatchingCallsDuringInteractive += 1
                }
            }
        }
    }

    func testSilentProbeDuringActiveInteractiveReadDoesNotDisableInteractionOrBlockMainThread() {
        let state = SimulatedSecurityState(initialAllowed: true)
        let interactiveEntered = DispatchSemaphore(value: 0)
        let allowInteractiveFinish = DispatchSemaphore(value: 0)
        let payload = Data("{\"google\":\"AIza-ok\"}".utf8)

        let backend = SystemKeychainBackend(
            securityOps: .init(
                getUserInteractionAllowed: { state.userInteractionAllowed },
                setUserInteractionAllowed: { state.setAllowed($0) },
                copyMatching: { _, _, allowUserInteraction in
                    if allowUserInteraction {
                        state.beginInteractiveCopy()
                        interactiveEntered.signal()
                        _ = allowInteractiveFinish.wait(timeout: .now() + .seconds(5))
                        let stillAllowed = state.userInteractionAllowed
                        state.endInteractiveCopy()
                        return stillAllowed ? (errSecSuccess, payload) : (errSecInteractionNotAllowed, nil)
                    } else {
                        state.recordSilentCopy()
                        return (errSecSuccess, payload)
                    }
                }
            )
        )

        let interactiveFinished = expectation(description: "interactive read finishes")
        let interactiveBox = ResultBox()
        DispatchQueue.global(qos: .userInitiated).async {
            interactiveBox.value = backend.readItem(
                service: KeychainAPIKeyStore.defaultServiceName,
                account: KeychainAPIKeyStore.consolidatedAccount,
                allowUserInteraction: true
            )
            interactiveFinished.fulfill()
        }

        XCTAssertEqual(interactiveEntered.wait(timeout: .now() + .seconds(2)), .success)

        // Main thread silent probe must return immediately without blocking or flipping the switch.
        let startMain = CFAbsoluteTimeGetCurrent()
        let mainSilent = backend.readItem(
            service: KeychainAPIKeyStore.defaultServiceName,
            account: KeychainAPIKeyStore.consolidatedAccount,
            allowUserInteraction: false
        )
        let mainElapsed = CFAbsoluteTimeGetCurrent() - startMain
        XCTAssertLessThan(mainElapsed, 0.2, "Silent probe must not block main thread while interactive read is active")
        XCTAssertEqual(mainSilent, KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false))

        // Concurrent background silent probe must also fail fast without touching global interaction flag.
        let bgSilentDone = expectation(description: "bg silent probe finishes")
        let bgSilentBox = ResultBox()
        DispatchQueue.global(qos: .utility).async {
            bgSilentBox.value = backend.readItem(
                service: KeychainAPIKeyStore.defaultServiceName,
                account: KeychainAPIKeyStore.consolidatedAccount,
                allowUserInteraction: false
            )
            bgSilentDone.fulfill()
        }
        wait(for: [bgSilentDone], timeout: 1.0)
        XCTAssertEqual(bgSilentBox.value, KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false))

        XCTAssertEqual(state.falseSetCountDuringInteractive, 0)
        XCTAssertEqual(state.silentCopyMatchingCallsDuringInteractive, 0)
        XCTAssertTrue(state.userInteractionAllowed)

        allowInteractiveFinish.signal()
        wait(for: [interactiveFinished], timeout: 2.0)
        XCTAssertEqual(interactiveBox.value?.result, .found(payload))
        XCTAssertEqual(state.interactiveSawAllowedFlags, [true])

        // After interactive read finishes, silent probe suppresses dialogs and restores true.
        let afterSilent = backend.readItem(
            service: KeychainAPIKeyStore.defaultServiceName,
            account: KeychainAPIKeyStore.consolidatedAccount,
            allowUserInteraction: false
        )
        XCTAssertEqual(afterSilent.result, .found(payload))
        XCTAssertEqual(state.silentSawAllowedFlags, [false])
        XCTAssertTrue(state.userInteractionAllowed)
    }

    func testOverlappingInteractiveReadsKeepProtectionUntilAllFinish() {
        let state = SimulatedSecurityState(initialAllowed: true)
        let enteredA = DispatchSemaphore(value: 0)
        let enteredB = DispatchSemaphore(value: 0)
        let finishA = DispatchSemaphore(value: 0)
        let finishB = DispatchSemaphore(value: 0)
        let payload = Data("{\"google\":\"AIza-ok\"}".utf8)

        let backend = SystemKeychainBackend(
            securityOps: .init(
                getUserInteractionAllowed: { state.userInteractionAllowed },
                setUserInteractionAllowed: { state.setAllowed($0) },
                copyMatching: { _, account, allowUserInteraction in
                    if allowUserInteraction {
                        state.beginInteractiveCopy()
                        if account == "A" {
                            enteredA.signal()
                            _ = finishA.wait(timeout: .now() + .seconds(5))
                        } else {
                            enteredB.signal()
                            _ = finishB.wait(timeout: .now() + .seconds(5))
                        }
                        let stillAllowed = state.userInteractionAllowed
                        state.endInteractiveCopy()
                        return stillAllowed ? (errSecSuccess, payload) : (errSecInteractionNotAllowed, nil)
                    } else {
                        state.recordSilentCopy()
                        return (errSecSuccess, payload)
                    }
                }
            )
        )

        let doneA = expectation(description: "interactive A done")
        let doneB = expectation(description: "interactive B done")
        let resultA = ResultBox()
        let resultB = ResultBox()

        DispatchQueue.global(qos: .userInitiated).async {
            resultA.value = backend.readItem(service: "svc", account: "A", allowUserInteraction: true)
            doneA.fulfill()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            resultB.value = backend.readItem(service: "svc", account: "B", allowUserInteraction: true)
            doneB.fulfill()
        }

        XCTAssertEqual(enteredA.wait(timeout: .now() + .seconds(2)), .success)
        XCTAssertEqual(enteredB.wait(timeout: .now() + .seconds(2)), .success)

        // Finish A while B is still active; protection must stay active for B.
        finishA.signal()
        wait(for: [doneA], timeout: 2.0)

        let midSilent = backend.readItem(service: "svc", account: "C", allowUserInteraction: false)
        XCTAssertEqual(midSilent, KeychainReadOutcome(result: .authFailed(status: errSecInteractionNotAllowed), requiredUserInteraction: false))
        XCTAssertEqual(state.falseSetCountDuringInteractive, 0)
        XCTAssertEqual(state.silentCopyMatchingCallsDuringInteractive, 0)

        finishB.signal()
        wait(for: [doneB], timeout: 2.0)

        XCTAssertEqual(resultA.value?.result, .found(payload))
        XCTAssertEqual(resultB.value?.result, .found(payload))

        let postSilent = backend.readItem(service: "svc", account: "C", allowUserInteraction: false)
        XCTAssertEqual(postSilent.result, .found(payload))
        XCTAssertEqual(state.silentSawAllowedFlags, [false])
        XCTAssertTrue(state.userInteractionAllowed)
    }

    func testInteractiveReadWaitsForInFlightSilentProbeBeforeReading() {
        let state = SimulatedSecurityState(initialAllowed: true)
        let silentEntered = DispatchSemaphore(value: 0)
        let allowSilentFinish = DispatchSemaphore(value: 0)
        let interactiveEntered = DispatchSemaphore(value: 0)
        let payload = Data("{\"google\":\"AIza-ok\"}".utf8)

        let backend = SystemKeychainBackend(
            securityOps: .init(
                getUserInteractionAllowed: { state.userInteractionAllowed },
                setUserInteractionAllowed: { state.setAllowed($0) },
                copyMatching: { _, _, allowUserInteraction in
                    if allowUserInteraction {
                        state.beginInteractiveCopy()
                        interactiveEntered.signal()
                        state.endInteractiveCopy()
                        return (errSecSuccess, payload)
                    } else {
                        state.recordSilentCopy()
                        silentEntered.signal()
                        _ = allowSilentFinish.wait(timeout: .now() + .seconds(5))
                        return (errSecInteractionNotAllowed, nil)
                    }
                }
            )
        )

        let silentDone = expectation(description: "silent done")
        let interactiveDone = expectation(description: "interactive done")
        let interactiveResult = ResultBox()

        DispatchQueue.global(qos: .utility).async {
            _ = backend.readItem(service: "svc", account: "k", allowUserInteraction: false)
            silentDone.fulfill()
        }
        XCTAssertEqual(silentEntered.wait(timeout: .now() + .seconds(2)), .success)
        XCTAssertFalse(state.userInteractionAllowed)

        DispatchQueue.global(qos: .userInitiated).async {
            interactiveResult.value = backend.readItem(service: "svc", account: "k", allowUserInteraction: true)
            interactiveDone.fulfill()
        }

        // Interactive read must wait until the in-flight silent probe completes and restores allowed=true.
        XCTAssertEqual(interactiveEntered.wait(timeout: .now() + .milliseconds(50)), .timedOut)

        allowSilentFinish.signal()
        wait(for: [silentDone, interactiveDone], timeout: 2.0)

        XCTAssertEqual(interactiveResult.value?.result, .found(payload))
        XCTAssertEqual(state.interactiveSawAllowedFlags, [true])
        XCTAssertTrue(state.userInteractionAllowed)

        let events = state.events
        let restoreIdx = events.firstIndex(of: "set(true)")
        let interactiveStartIdx = events.firstIndex(of: "interactiveStart(true)")
        XCTAssertNotNil(restoreIdx)
        XCTAssertNotNil(interactiveStartIdx)
        if let restoreIdx, let interactiveStartIdx {
            XCTAssertLessThan(restoreIdx, interactiveStartIdx)
        }
    }

    func testSilentProbeOutsideInteractiveReadSuppressesDialogAndRestoresPreviousState() {
        // Initial true -> found
        let stateTrueFound = SimulatedSecurityState(initialAllowed: true)
        let payload = Data("{\"google\":\"AIza-ok\"}".utf8)
        let backendTrueFound = SystemKeychainBackend(
            securityOps: .init(
                getUserInteractionAllowed: { stateTrueFound.userInteractionAllowed },
                setUserInteractionAllowed: { stateTrueFound.setAllowed($0) },
                copyMatching: { _, _, _ in
                    stateTrueFound.recordSilentCopy()
                    return (errSecSuccess, payload)
                }
            )
        )
        let foundOutcome = backendTrueFound.readItem(service: "svc", account: "k", allowUserInteraction: false)
        XCTAssertEqual(foundOutcome.result, .found(payload))
        XCTAssertEqual(stateTrueFound.silentSawAllowedFlags, [false])
        XCTAssertEqual(stateTrueFound.setHistory, [false, true])
        XCTAssertTrue(stateTrueFound.userInteractionAllowed)

        // Initial true -> notFound
        let stateTrueNotFound = SimulatedSecurityState(initialAllowed: true)
        let backendTrueNotFound = SystemKeychainBackend(
            securityOps: .init(
                getUserInteractionAllowed: { stateTrueNotFound.userInteractionAllowed },
                setUserInteractionAllowed: { stateTrueNotFound.setAllowed($0) },
                copyMatching: { _, _, _ in
                    stateTrueNotFound.recordSilentCopy()
                    return (errSecItemNotFound, nil)
                }
            )
        )
        let notFoundOutcome = backendTrueNotFound.readItem(service: "svc", account: "k", allowUserInteraction: false)
        XCTAssertEqual(notFoundOutcome, KeychainReadOutcome(result: .notFound, requiredUserInteraction: false))
        XCTAssertEqual(stateTrueNotFound.silentSawAllowedFlags, [false])
        XCTAssertEqual(stateTrueNotFound.setHistory, [false, true])
        XCTAssertTrue(stateTrueNotFound.userInteractionAllowed)

        // Initial false -> restores false
        let stateFalse = SimulatedSecurityState(initialAllowed: false)
        let backendFalse = SystemKeychainBackend(
            securityOps: .init(
                getUserInteractionAllowed: { stateFalse.userInteractionAllowed },
                setUserInteractionAllowed: { stateFalse.setAllowed($0) },
                copyMatching: { _, _, _ in
                    stateFalse.recordSilentCopy()
                    return (errSecInteractionNotAllowed, nil)
                }
            )
        )
        let authFailOutcome = backendFalse.readItem(service: "svc", account: "k", allowUserInteraction: false)
        XCTAssertEqual(authFailOutcome.result, .authFailed(status: errSecInteractionNotAllowed))
        XCTAssertEqual(stateFalse.silentSawAllowedFlags, [false])
        XCTAssertEqual(stateFalse.setHistory, [false, false])
        XCTAssertFalse(stateFalse.userInteractionAllowed)
    }

    private final class ResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: KeychainReadOutcome?

        var value: KeychainReadOutcome? {
            get { lock.withLock { storage } }
            set { lock.withLock { storage = newValue } }
        }
    }
}
