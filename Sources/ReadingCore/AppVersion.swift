import Foundation

public enum AppVersionError: Error, Equatable, Sendable, LocalizedError {
    case missingFile(String)
    case empty
    case invalidFormat(String)

    public var errorDescription: String? {
        switch self {
        case .missingFile(let path):
            return "找不到版本檔案：\(path)"
        case .empty:
            return "版本號不可為空"
        case .invalidFormat(let value):
            return "版本號格式不合法（需符合 MAJOR.MINOR.PATCH）：\(value)"
        }
    }
}

public struct AppVersion: Equatable, Hashable, Sendable, CustomStringConvertible {
    public static let defaultFallback = AppVersion(validatedRawValue: "0.0.0")

    public let rawValue: String

    public var displayString: String {
        "v\(rawValue)"
    }

    public var description: String {
        displayString
    }

    private init(validatedRawValue: String) {
        self.rawValue = validatedRawValue
    }

    public static func parse(_ raw: String) throws -> AppVersion {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AppVersionError.empty
        }
        guard !trimmed.contains("\n"), !trimmed.contains("\r") else {
            throw AppVersionError.invalidFormat(trimmed)
        }
        guard isValidSemVer(trimmed) else {
            throw AppVersionError.invalidFormat(trimmed)
        }
        return AppVersion(validatedRawValue: trimmed)
    }

    public static func read(from fileURL: URL) throws -> AppVersion {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw AppVersionError.missingFile(fileURL.path)
        }
        let raw = try String(contentsOf: fileURL, encoding: .utf8)
        return try parse(raw)
    }

    public static func resolveCurrent(
        bundle: Bundle = .main,
        versionFileURL: URL? = nil,
        fallback: AppVersion = .defaultFallback
    ) -> AppVersion {
        let candidateFileURL = versionFileURL ?? bundle.url(forResource: "VERSION", withExtension: nil)
        return resolveCurrent(
            infoDictionary: bundle.infoDictionary,
            versionFileURL: candidateFileURL,
            fallback: fallback
        )
    }

    public static func resolveCurrent(
        infoDictionary: [String: Any]?,
        versionFileURL: URL? = nil,
        fallback: AppVersion = .defaultFallback
    ) -> AppVersion {
        if let shortVersion = infoDictionary?["CFBundleShortVersionString"] as? String,
           let parsed = try? parse(shortVersion) {
            return parsed
        }
        if let fileURL = versionFileURL,
           let parsed = try? read(from: fileURL) {
            return parsed
        }
        return fallback
    }

    private static func isValidSemVer(_ value: String) -> Bool {
        let pattern = #"^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }
}
