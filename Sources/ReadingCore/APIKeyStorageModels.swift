import Foundation

/// Device-local storage backend preference for AI provider API keys (ADR-0020).
/// Never persisted inside `user.sqlite` so restoring a database backup onto another Mac
/// never overwrites the target device's security choice.
public enum APIKeyStorageMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case keychain
    case localEncryptedFile

    public var id: String { rawValue }
}

/// Errors raised by Phase 7-5.5 dual-mode API key storage backends.
public enum APIKeyStorageError: Error, LocalizedError, Sendable, Equatable {
    case keychainAccessDenied(status: Int32)
    case keychainAuthNotPermanent
    case keychainUnavailable(status: Int32, detail: String)
    case localFileDecryptionFailed(detail: String)
    case localFileIOFailed(detail: String)

    public var errorDescription: String? {
        switch self {
        case .keychainAccessDenied(let status):
            return "未取得 macOS 鑰匙圈授權（狀態碼 \(status)）。"
        case .keychainAuthNotPermanent:
            return "尚未在 macOS 鑰匙圈點選「永遠允許」。"
        case .keychainUnavailable(let status, let detail):
            return detail.isEmpty
                ? "macOS 鑰匙圈暫時無法存取（狀態碼 \(status)）。"
                : "macOS 鑰匙圈暫時無法存取（狀態碼 \(status)：\(detail)）。"
        case .localFileDecryptionFailed(let detail):
            return detail.isEmpty
                ? "本機加密檔無法於此裝置解開，請重新設定 API 金鑰。"
                : "本機加密檔無法於此裝置解開（\(detail)），請重新設定 API 金鑰。"
        case .localFileIOFailed(let detail):
            return detail.isEmpty
                ? "無法讀寫本機加密檔。"
                : "無法讀寫本機加密檔：\(detail)"
        }
    }
}
