import Foundation
import XCTest
@testable import ReadingCore

/// Phase 5-2.1 (#121): 朗讀引擎與雙引擎聲線偏好持久層、舊版資料庫平滑升級與 SQLite 備份還原測試。
final class Phase52SpeechPreferencesTests: XCTestCase {

    func testSpeechPreferencesDefaultsAndLegacyDBUpgradeAndRoundTrip() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase52-speech-prefs-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        // 1. Fresh DB defaults: system engine, nil system voice, "af_heart" neural voice
        let db1 = try UserDatabase(path: tempURL.path)
        let service1 = ReadingService(userDB: db1)
        let fresh = try service1.getPreferences()
        XCTAssertEqual(fresh.speechEngine, .system)
        XCTAssertNil(fresh.systemSpeechVoiceId)
        XCTAssertEqual(fresh.neuralSpeechVoiceId, "af_heart")

        // 2. Legacy DB row without Phase 5-2 speech keys decodes safely with defaults
        let rawSQL = try SQLiteDatabase(path: tempURL.path, readOnly: false)
        try rawSQL.execute(
            "INSERT OR REPLACE INTO preferences (key, value, updated_at) VALUES ('speechRate', 'fast', 1000);"
        )
        let legacy = try db1.fetchPreferences()
        XCTAssertEqual(legacy.speechRate, .fast)
        XCTAssertEqual(legacy.speechEngine, .system)
        XCTAssertNil(legacy.systemSpeechVoiceId)
        XCTAssertEqual(legacy.neuralSpeechVoiceId, "af_heart")

        // 3. Legacy Codable JSON without new keys also decodes smoothly with defaults
        let legacyJSON = #"{"theme":"dark","fontSize":"large","showExtendedHighlights":false,"speechRate":"slow"}"#
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.theme, .dark)
        XCTAssertEqual(decoded.speechEngine, .system)
        XCTAssertNil(decoded.systemSpeechVoiceId)
        XCTAssertEqual(decoded.neuralSpeechVoiceId, "af_heart")

        // 4. Persist updated dual-engine voices & engine selection across reopen
        var updated = legacy
        updated.speechEngine = .localNeural
        updated.systemSpeechVoiceId = "com.apple.voice.enhanced.en-GB.Daniel"
        updated.neuralSpeechVoiceId = "bf_emma"
        try service1.savePreferences(updated)

        let reopened = try ReadingService(userDBPath: tempURL.path)
        let reloaded = try reopened.getPreferences()
        XCTAssertEqual(reloaded.speechEngine, .localNeural)
        XCTAssertEqual(reloaded.systemSpeechVoiceId, "com.apple.voice.enhanced.en-GB.Daniel")
        XCTAssertEqual(reloaded.neuralSpeechVoiceId, "bf_emma")

        // 5. Clearing systemSpeechVoiceId back to nil persists cleanly
        var clearedSystemVoice = reloaded
        clearedSystemVoice.systemSpeechVoiceId = nil
        try reopened.savePreferences(clearedSystemVoice)
        let afterClear = try reopened.getPreferences()
        XCTAssertNil(afterClear.systemSpeechVoiceId)
        XCTAssertEqual(afterClear.neuralSpeechVoiceId, "bf_emma")
    }

    func testSQLiteBackupExportAndImportPreservesSpeechEngineAndDualVoices() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase52-speech-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sourcePath = dir.appendingPathComponent("source.sqlite").path
        let backupURL = dir.appendingPathComponent("backup.sqlite")
        let targetPath = dir.appendingPathComponent("target.sqlite").path

        let sourceService = try ReadingService(userDBPath: sourcePath)
        var prefs = try sourceService.getPreferences()
        prefs.speechEngine = .localNeural
        prefs.systemSpeechVoiceId = "com.apple.voice.compact.en-US.Samantha"
        prefs.neuralSpeechVoiceId = "bm_george"
        prefs.speechRate = .slightlyFast
        try sourceService.savePreferences(prefs)
        try sourceService.exportBackup(to: backupURL)

        let targetService = try ReadingService(userDBPath: targetPath)
        XCTAssertEqual(try targetService.getPreferences().speechEngine, .system)
        try targetService.importBackup(from: backupURL)

        let restored = try targetService.getPreferences()
        XCTAssertEqual(restored.speechEngine, .localNeural)
        XCTAssertEqual(restored.systemSpeechVoiceId, "com.apple.voice.compact.en-US.Samantha")
        XCTAssertEqual(restored.neuralSpeechVoiceId, "bm_george")
        XCTAssertEqual(restored.speechRate, .slightlyFast)
    }
}
