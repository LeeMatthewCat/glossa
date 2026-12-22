import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-2.5 (#125): 開源授權合規文件 `THIRD-PARTY-NOTICES.md` 與設定頁授權鳴謝清單守衛測試。
@MainActor
final class Phase52LicenseAndComplianceGuardTests: XCTestCase {

    func testThirdPartyNoticesFileContainsAllRequiredTTSLicenseAttributionsAndSourceLinks() throws {
        let repoRoot = try resolveRepoRoot()
        let noticesURL = repoRoot.appendingPathComponent("THIRD-PARTY-NOTICES.md")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: noticesURL.path),
            "專案根目錄必須存在 THIRD-PARTY-NOTICES.md 文件（#125 / ADR-0009）"
        )

        let content = try String(contentsOf: noticesURL, encoding: .utf8)
        let requiredFragments: [(label: String, fragment: String)] = [
            ("FluidAudio repo", "https://github.com/FluidInference/FluidAudio"),
            ("FluidAudio Apache-2.0", "Apache License"),
            ("NemoTextProcessing source", "https://github.com/FluidInference/text-processing-rs"),
            ("text-processing-rs v0.3.4", "v0.3.4"),
            ("Kokoro-82M upstream", "hexgrad/Kokoro-82M"),
            ("mattmireles NOTICE", "https://github.com/mattmireles/kokoro-coreml"),
            ("mattmireles-LICENSE retention", "mattmireles-LICENSE"),
            ("mattmireles-LICENSE Apache-2.0 text", "Version 2.0, January 2004"),
            ("Misaki / BART G2P", "Misaki"),
            ("FastClusterWrapper BSD-2-Clause", "BSD-2-Clause"),
            ("FastClusterWrapper author", "Daniel Müllner"),
            ("LuxTtsG2pResources eSpeak NG", "GPL-3.0-or-later"),
            ("LuxTtsG2pResources FrequencyWords", "CC-BY-SA-4.0"),
            ("LuxTtsG2pResources dwyl Unlicense", "https://github.com/dwyl/english-words")
        ]

        for item in requiredFragments {
            XCTAssertTrue(
                content.contains(item.fragment),
                "THIRD-PARTY-NOTICES.md 缺少必要授權聲明或來源連結（\(item.label)）：\(item.fragment)"
            )
        }
    }

    func testSettingsLicenseAttributionsIncludeAllRequiredLocalTTSAndDictionaryEntries() {
        let ttsLicenses = SettingsView.localTTSSpeechLicenses
        XCTAssertGreaterThanOrEqual(ttsLicenses.count, 5)

        let combinedNamesAndNotes = ttsLicenses
            .map { "\($0.name) | \($0.license) | \($0.url ?? "") | \($0.note ?? "")" }
            .joined(separator: "\n")

        let requiredSettingsFragments = [
            "FluidAudio",
            "https://github.com/FluidInference/FluidAudio",
            "NemoTextProcessing",
            "https://github.com/FluidInference/text-processing-rs",
            "v0.3.4",
            "Kokoro-82M",
            "mattmireles/kokoro-coreml",
            "FastClusterWrapper",
            "BSD-2-Clause",
            "LuxTtsG2pResources",
            "GPL-3.0-or-later",
            "CC-BY-SA-4.0",
            "Unlicense"
        ]
        for fragment in requiredSettingsFragments {
            XCTAssertTrue(
                combinedNamesAndNotes.contains(fragment),
                "設定頁「說明與教學 → 授權鳴謝」缺少必要本機 TTS 朗讀條目：\(fragment)"
            )
        }

        // Combined attributions helper keeps dictionary attributions alongside TTS speech attributions
        let merged = SettingsView.combinedLicenses(dictionaryLicenses: [])
        XCTAssertTrue(merged.contains(where: { $0.name.contains("Kaikki.org") }))
        XCTAssertTrue(merged.contains(where: { $0.name.contains("FluidAudio") }))
        XCTAssertTrue(merged.contains(where: { $0.name.contains("NemoTextProcessing") }))
    }

    private func resolveRepoRoot() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                return dir
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(domain: "Phase52LicenseGuard", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot find repo root"])
    }
}
