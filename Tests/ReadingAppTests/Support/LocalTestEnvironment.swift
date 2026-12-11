import Foundation
import ReadingCore

/// 手動開關與本地實測金鑰（`.env.test.local`）的安全讀取器。
///
/// 規則：
/// - 預設兩個開關都是關的，測試會自動略過，不連真實網路、不消耗額度、不跳系統密碼視窗。
/// - 只有 `READING_TEST_REAL_AI=1` 時才會去讀 `.env.test.local`；開關沒開時連檔案都不開。
/// - `.env.test.local` 已被 `.gitignore` 排除，金鑰不會進入 Git。
struct LocalTestEnvironment {
    static let realAISwitchName = "READING_TEST_REAL_AI"
    static let realSystemSwitchName = "READING_TEST_REAL_SYSTEM"
    static let envFileName = ".env.test.local"

    private let processEnvironment: [String: String]
    private let envFileURL: URL?
    private let fileReader: (URL) -> String?

    init(
        processEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        envFileURL: URL? = LocalTestEnvironment.defaultEnvFileURL(),
        fileReader: @escaping (URL) -> String? = { try? String(contentsOf: $0, encoding: .utf8) }
    ) {
        self.processEnvironment = processEnvironment
        self.envFileURL = envFileURL
        self.fileReader = fileReader
    }

    /// 開啟後才會跑真實 AI 供應商的冒煙測試。
    var isRealAIEnabled: Bool { Self.isOn(processEnvironment[Self.realAISwitchName]) }

    /// 開啟後才會跑真實 Mac 密碼本與內建字典的冒煙測試。
    var isRealSystemEnabled: Bool { Self.isOn(processEnvironment[Self.realSystemSwitchName]) }

    /// 讀取 `.env.test.local` 的值。真實 AI 開關沒開時一律回傳 nil，且不會開檔。
    func value(forKey key: String) -> String? {
        guard isRealAIEnabled, let envFileURL, let content = fileReader(envFileURL) else { return nil }
        return Self.parse(content)[key]
    }

    /// 取得某家 AI 供應商的實測金鑰（`GOOGLE_API_KEY` / `OPENAI_API_KEY` 這種命名）。
    func realAIKey(for provider: AIProviderKind) -> String? {
        value(forKey: "\(provider.rawValue.uppercased())_API_KEY")
    }

    static func defaultEnvFileURL(filePath: String = #filePath) -> URL? {
        var dir = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                return dir.appendingPathComponent(envFileName)
            }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    private static func isOn(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return ["1", "true", "yes", "on"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
    }

    private static func parse(_ content: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            var value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let first = value.first, let last = value.last,
               (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty, !value.isEmpty { result[key] = value }
        }
        return result
    }
}
