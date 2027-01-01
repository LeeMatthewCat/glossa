import Foundation
import ReadingCore
import XCTest

final class AppVersionSyncTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // GuardsAndPerf
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testRootVersionFileExistsAndParsesAsValidSemVer() throws {
        let versionURL = repoRoot.appendingPathComponent("VERSION")
        XCTAssertTrue(FileManager.default.fileExists(atPath: versionURL.path), "專案根目錄必須存在 VERSION 檔案")

        let rawFileText = try String(contentsOf: versionURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(rawFileText.contains("\n"), "VERSION 檔案應為單行版本號")
        XCTAssertFalse(rawFileText.hasPrefix("v") || rawFileText.hasPrefix("V"), "VERSION 檔案不應包含 v 前綴")
        XCTAssertNotNil(
            rawFileText.range(
                of: #"^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$"#,
                options: .regularExpression
            ),
            "VERSION 檔案必須符合標準 SemVer 格式：\(rawFileText)"
        )

        let version = try AppVersion.read(from: versionURL)
        XCTAssertEqual(version.rawValue, rawFileText)
        XCTAssertEqual(version.displayString, "v\(rawFileText)")
        XCTAssertNotEqual(version.rawValue, "0.0.0", "正式發版後根目錄 VERSION 不可停留在開發佔位值 0.0.0")
    }

    func testParseTrimsWhitespaceAndFormatsDisplayPrefix() throws {
        let parsed = try AppVersion.parse("  1.2.3\n")
        XCTAssertEqual(parsed.rawValue, "1.2.3")
        XCTAssertEqual(parsed.displayString, "v1.2.3")

        let prerelease = try AppVersion.parse("0.1.0-beta.1")
        XCTAssertEqual(prerelease.rawValue, "0.1.0-beta.1")
        XCTAssertEqual(prerelease.displayString, "v0.1.0-beta.1")
    }

    func testParseRejectsEmptyAndMalformedVersions() {
        XCTAssertThrowsError(try AppVersion.parse("")) { error in
            XCTAssertEqual(error as? AppVersionError, .empty)
        }
        XCTAssertThrowsError(try AppVersion.parse("   \n")) { error in
            XCTAssertEqual(error as? AppVersionError, .empty)
        }
        for invalid in ["v0.0.0", "1.0", "1.0.0.0", "abc", "1.2.x", "0.1.0\n0.2.0"] {
            XCTAssertThrowsError(try AppVersion.parse(invalid), "應拒絕不合法版本號：\(invalid)") { error in
                guard case .invalidFormat = error as? AppVersionError else {
                    return XCTFail("預期 .invalidFormat，實際為 \(error)")
                }
            }
        }
    }

    func testReadThrowsMissingFileForNonexistentPath() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-missing-version-\(UUID().uuidString)")
        XCTAssertThrowsError(try AppVersion.read(from: missing)) { error in
            XCTAssertEqual(error as? AppVersionError, .missingFile(missing.path))
        }
    }

    func testResolveCurrentReadsBundleVersionAndFallsBackToVersionFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-version-resolve-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let versionFile = tempDir.appendingPathComponent("VERSION")
        try "0.4.2\n".write(to: versionFile, atomically: true, encoding: .utf8)

        let fromDict = AppVersion.resolveCurrent(
            infoDictionary: ["CFBundleShortVersionString": "0.9.1"],
            versionFileURL: versionFile
        )
        XCTAssertEqual(fromDict.rawValue, "0.9.1")
        XCTAssertEqual(fromDict.displayString, "v0.9.1")

        let fromFile = AppVersion.resolveCurrent(
            infoDictionary: [:],
            versionFileURL: versionFile
        )
        XCTAssertEqual(fromFile.rawValue, "0.4.2")
        XCTAssertEqual(fromFile.displayString, "v0.4.2")
    }

    func testReadVersionScriptValidatesPresentMissingAndMalformedFiles() throws {
        let scriptURL = repoRoot.appendingPathComponent("scripts/read-version.sh")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: scriptURL.path), "scripts/read-version.sh 必須可執行")

        let versionURL = repoRoot.appendingPathComponent("VERSION")
        let expectedVersion = try AppVersion.read(from: versionURL)
        let okResult = try runShell(scriptURL: scriptURL, arguments: [versionURL.path])
        XCTAssertEqual(okResult.status, 0, "讀取根目錄 VERSION 應該成功：\(okResult.stderr)")
        let scriptOutput = okResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(scriptOutput, expectedVersion.rawValue)
        let parsedFromScript = try AppVersion.parse(scriptOutput)
        XCTAssertEqual(parsedFromScript.displayString, "v\(scriptOutput)")
        XCTAssertNotEqual(scriptOutput, "0.0.0", "scripts/read-version.sh 讀到的版本號不可停留在開發佔位值 0.0.0")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-script-version-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let missingResult = try runShell(
            scriptURL: scriptURL,
            arguments: [tempDir.appendingPathComponent("VERSION").path]
        )
        XCTAssertNotEqual(missingResult.status, 0, "缺少 VERSION 時腳本應失敗")
        XCTAssertFalse(missingResult.stderr.isEmpty)

        let badFile = tempDir.appendingPathComponent("VERSION")
        try "not-a-semver\n".write(to: badFile, atomically: true, encoding: .utf8)
        let badResult = try runShell(scriptURL: scriptURL, arguments: [badFile.path])
        XCTAssertNotEqual(badResult.status, 0, "格式異常的 VERSION 應讓腳本失敗")
        XCTAssertFalse(badResult.stderr.isEmpty)
    }

    func testPackagingAndSandboxScriptsSyncVersionToBothPlistKeys() throws {
        let scripts = [
            repoRoot.appendingPathComponent("scripts/package-mac-app.sh"),
            repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh")
        ]

        for scriptURL in scripts {
            let content = try String(contentsOf: scriptURL, encoding: .utf8)
            XCTAssertTrue(content.contains("read-version.sh"), "\(scriptURL.lastPathComponent) 必須透過 scripts/read-version.sh 讀取 VERSION")
            XCTAssertTrue(
                content.contains("<key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>"),
                "\(scriptURL.lastPathComponent) 必須將 APP_VERSION 寫入 CFBundleShortVersionString"
            )
            XCTAssertTrue(
                content.contains("<key>CFBundleVersion</key><string>${APP_VERSION}</string>"),
                "\(scriptURL.lastPathComponent) 必須將 APP_VERSION 寫入 CFBundleVersion"
            )
            XCTAssertFalse(content.contains("1.0.0-sandbox"), "\(scriptURL.lastPathComponent) 不可再硬編碼舊版號")
            XCTAssertFalse(content.contains("<string>1.0.0</string>"), "\(scriptURL.lastPathComponent) 不可再硬編碼舊版號")
        }
    }

    private func runShell(scriptURL: URL, arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["bash", scriptURL.path] + arguments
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
