import Foundation
import XCTest
@testable import ReadingCore

/// Phase 7-3.3 (#170 / ADR-0016): 驗證「整體介面縮放（80%–130%）」數值模型、步進夾緊、
/// SQLite 持久化、舊資料庫／JSON 相容，以及與「閱讀文字大小」的完全獨立性。
final class Phase73InterfaceZoomPreferencesTests: XCTestCase {

    func testInterfaceZoomStepsBoundsClampingAndLabels() {
        XCTAssertEqual(InterfaceZoom.default, .p100)
        XCTAssertEqual(InterfaceZoom.allCases.map(\.percent), [80, 90, 100, 110, 120, 130])
        XCTAssertEqual(InterfaceZoom.allCases.map(\.label), ["80%", "90%", "100%", "110%", "120%", "130%"])
        XCTAssertEqual(InterfaceZoom.p80.scaleFactor, 0.8, accuracy: 0.0001)
        XCTAssertEqual(InterfaceZoom.p100.scaleFactor, 1.0, accuracy: 0.0001)
        XCTAssertEqual(InterfaceZoom.p130.scaleFactor, 1.3, accuracy: 0.0001)

        // 邊界判定與夾緊
        XCTAssertFalse(InterfaceZoom.p80.canZoomOut)
        XCTAssertTrue(InterfaceZoom.p80.canZoomIn)
        XCTAssertFalse(InterfaceZoom.p80.isDefault)
        XCTAssertEqual(InterfaceZoom.p80.zoomedOut(), .p80)
        XCTAssertEqual(InterfaceZoom.p80.zoomedIn(), .p90)

        XCTAssertTrue(InterfaceZoom.p100.canZoomOut)
        XCTAssertTrue(InterfaceZoom.p100.canZoomIn)
        XCTAssertTrue(InterfaceZoom.p100.isDefault)
        XCTAssertEqual(InterfaceZoom.p100.zoomedIn(), .p110)
        XCTAssertEqual(InterfaceZoom.p100.zoomedOut(), .p90)

        XCTAssertTrue(InterfaceZoom.p130.canZoomOut)
        XCTAssertFalse(InterfaceZoom.p130.canZoomIn)
        XCTAssertFalse(InterfaceZoom.p130.isDefault)
        XCTAssertEqual(InterfaceZoom.p130.zoomedIn(), .p130)
        XCTAssertEqual(InterfaceZoom.p130.zoomedOut(), .p120)

        // 異常整數夾緊與最近 10% 對齊
        XCTAssertEqual(InterfaceZoom.clamped(percent: 50), .p80)
        XCTAssertEqual(InterfaceZoom.clamped(percent: 84), .p80)
        XCTAssertEqual(InterfaceZoom.clamped(percent: 86), .p90)
        XCTAssertEqual(InterfaceZoom.clamped(percent: 100), .p100)
        XCTAssertEqual(InterfaceZoom.clamped(percent: 125), .p130)
        XCTAssertEqual(InterfaceZoom.clamped(percent: 200), .p130)
    }

    func testInterfaceZoomPersistenceLegacyUpgradeAndFontSizeIndependence() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase73-ui-zoom-prefs-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        // 1. 全新資料庫預設 100% 與標準閱讀字級
        let db1 = try UserDatabase(path: tempURL.path)
        let service1 = ReadingService(userDB: db1)
        let fresh = try service1.getPreferences()
        XCTAssertEqual(fresh.interfaceZoom, .p100)
        XCTAssertEqual(fresh.fontSize, .standard)

        // 2. 舊版資料庫缺少 interfaceZoom 鍵時平滑退回 100%
        let rawSQL = try SQLiteDatabase(path: tempURL.path, readOnly: false)
        try rawSQL.execute(
            "INSERT OR REPLACE INTO preferences (key, value, updated_at) VALUES ('readerFontSize', 'large', 1000);"
        )
        let legacy = try db1.fetchPreferences()
        XCTAssertEqual(legacy.fontSize, .large)
        XCTAssertEqual(legacy.interfaceZoom, .p100)

        // 3. 舊版 JSON 缺少 interfaceZoom 時預設 100%
        let legacyJSON = #"{"theme":"paper","fontSize":"small","showExtendedHighlights":true}"#
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.fontSize, .small)
        XCTAssertEqual(decoded.interfaceZoom, .p100)

        // 4. 儲存 120% 後重新開啟資料庫可讀回，且不改動 readerFontSize
        var updated = legacy
        updated.interfaceZoom = .p120
        try service1.savePreferences(updated)

        let reopened = try ReadingService(userDBPath: tempURL.path)
        let reloaded = try reopened.getPreferences()
        XCTAssertEqual(reloaded.interfaceZoom, .p120)
        XCTAssertEqual(reloaded.fontSize, .large)

        // 5. 調整閱讀文字大小完全不影響介面縮放
        var fontChanged = reloaded
        fontChanged.fontSize = .small
        try reopened.savePreferences(fontChanged)
        let afterFontChange = try reopened.getPreferences()
        XCTAssertEqual(afterFontChange.fontSize, .small)
        XCTAssertEqual(afterFontChange.interfaceZoom, .p120)
    }
}
