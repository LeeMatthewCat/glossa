import CryptoKit
import Darwin
import Foundation
import IOKit
import ReadingCore

/// Thin injectable boundary for local device identity used to derive the encrypted key file secret.
public protocol DeviceIdentityProviding: Sendable {
    func hardwareUUID() -> String
    func accountUsername() -> String
}

/// Production macOS identity provider using `IOPlatformUUID` and the current account name.
public struct SystemDeviceIdentityProvider: DeviceIdentityProviding {
    public init() {}

    public func hardwareUUID() -> String {
        let matching = IOServiceMatching("IOPlatformExpertDevice")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let cfValue = IORegistryEntryCreateCFProperty(
                service,
                kIOPlatformUUIDKey as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue(),
               let uuid = cfValue as? String,
               !uuid.isEmpty {
                return uuid
            }
        }

        // Fallback via POSIX `gethostuuid` if IOKit lookup fails.
        var hostUUID = uuid_t(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var timeout = timespec(tv_sec: 1, tv_nsec: 0)
        if gethostuuid(&hostUUID, &timeout) == 0 {
            return UUID(uuid: hostUUID).uuidString
        }
        return "glossa-unknown-host"
    }

    public func accountUsername() -> String {
        NSUserName()
    }
}

/// Local encrypted API key file store (ADR-0020).
/// Stored separately from `user.sqlite`, restricted to `0600`, excluded from Time Machine backups,
/// encrypted with AES-256-GCM using HKDF-SHA256 over device UUID + username + random salt,
/// and replaced atomically via temp file + `rename(2)`.
public final class LocalEncryptedAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private struct Envelope: Codable {
        let version: Int
        let salt: Data
        let combinedSealedBox: Data
    }

    private static let currentEnvelopeVersion = 1
    private static let saltByteCount = 32
    private static let keyMaterialDomain = "com.glossa.local-api-keys.v1"
    private static let hkdfInfo = Data("glossa-api-keys-aes256gcm-v1".utf8)
    private static let aad = Data("glossa-api-keys-v1".utf8)

    public let fileURL: URL
    private let deviceIdentity: any DeviceIdentityProviding
    private let lock = NSLock()

    public init(
        fileURL: URL,
        deviceIdentity: any DeviceIdentityProviding = SystemDeviceIdentityProvider()
    ) {
        self.fileURL = fileURL
        self.deviceIdentity = deviceIdentity
    }

    public static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Glossa", isDirectory: true)
            .appendingPathComponent("api-keys.enc")
    }

    public var fileExists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    public func apiKey(for provider: AIProviderKind) throws -> String? {
        try loadAllKeys()[provider]
    }

    public func setAPIKey(_ key: String?, for provider: AIProviderKind) throws {
        var existing: [AIProviderKind: String]
        do {
            existing = try loadAllKeys()
        } catch APIKeyStorageError.localFileDecryptionFailed {
            // Allow saving a fresh key cleanly after a device/account change invalidates the old file.
            existing = [:]
        }

        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            existing.removeValue(forKey: provider)
        } else {
            existing[provider] = trimmed
        }
        try saveAllKeys(existing)
    }

    public func loadAllKeys() throws -> [AIProviderKind: String] {
        try lock.withLock {
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                return [:]
            }
            let fileData: Data
            do {
                fileData = try Data(contentsOf: fileURL)
            } catch {
                throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
            }

            guard let envelope = try? JSONDecoder().decode(Envelope.self, from: fileData),
                  envelope.version == Self.currentEnvelopeVersion,
                  envelope.salt.count == Self.saltByteCount else {
                throw APIKeyStorageError.localFileDecryptionFailed(detail: "檔案格式損毀或不相容")
            }

            let key = deriveKey(salt: envelope.salt)
            let plaintext: Data
            do {
                let sealedBox = try AES.GCM.SealedBox(combined: envelope.combinedSealedBox)
                plaintext = try AES.GCM.open(sealedBox, using: key, authenticating: Self.aad)
            } catch {
                throw APIKeyStorageError.localFileDecryptionFailed(detail: "裝置或帳號識別不符")
            }

            guard let raw = try? JSONDecoder().decode([String: String].self, from: plaintext) else {
                throw APIKeyStorageError.localFileDecryptionFailed(detail: "內容解析失敗")
            }

            var result: [AIProviderKind: String] = [:]
            for (providerKey, value) in raw {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if let provider = AIProviderKind(rawValue: providerKey), !trimmed.isEmpty {
                    result[provider] = trimmed
                }
            }
            return result
        }
    }

    public func saveAllKeys(_ keys: [AIProviderKind: String]) throws {
        try lock.withLock {
            var cleaned: [String: String] = [:]
            for (provider, value) in keys {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    cleaned[provider.rawValue] = trimmed
                }
            }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let plaintext: Data
            do {
                plaintext = try encoder.encode(cleaned)
            } catch {
                throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
            }

            let saltKey = SymmetricKey(size: .bits256)
            let salt = saltKey.withUnsafeBytes { Data($0) }
            let derivedKey = deriveKey(salt: salt)

            let combined: Data
            do {
                let sealed = try AES.GCM.seal(plaintext, using: derivedKey, authenticating: Self.aad)
                guard let boxData = sealed.combined else {
                    throw APIKeyStorageError.localFileIOFailed(detail: "無法產生認證加密資料")
                }
                combined = boxData
            } catch let storageError as APIKeyStorageError {
                throw storageError
            } catch {
                throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
            }

            let envelopeData: Data
            do {
                let envelope = Envelope(
                    version: Self.currentEnvelopeVersion,
                    salt: salt,
                    combinedSealedBox: combined
                )
                envelopeData = try encoder.encode(envelope)
            } catch {
                throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
            }

            try writeAtomicallyWithRestrictedPermissions(envelopeData)
        }
    }

    public func deleteFile() throws {
        try lock.withLock {
            let fm = FileManager.default
            guard fm.fileExists(atPath: fileURL.path) else { return }
            do {
                try fm.removeItem(at: fileURL)
            } catch {
                throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
            }
        }
    }

    // MARK: - Crypto & Atomic File Helpers

    private func deriveKey(salt: Data) -> SymmetricKey {
        let uuid = deviceIdentity.hardwareUUID()
        let user = deviceIdentity.accountUsername()
        let ikmString = "\(uuid)\0\(user)\0\(Self.keyMaterialDomain)"
        let ikm = SymmetricKey(data: Data(ikmString.utf8))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: salt,
            info: Self.hkdfInfo,
            outputByteCount: 32
        )
    }

    private func writeAtomicallyWithRestrictedPermissions(_ data: Data) throws {
        let fm = FileManager.default
        let parentDir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        } catch {
            throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
        }

        let tempName = ".\(fileURL.lastPathComponent).tmp-\(UUID().uuidString)"
        var tempURL = parentDir.appendingPathComponent(tempName)
        let fd = open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            let message = String(cString: strerror(errno))
            throw APIKeyStorageError.localFileIOFailed(detail: "無法建立暫存加密檔：\(message)")
        }

        do {
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()

            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try tempURL.setResourceValues(resourceValues)

            if Darwin.rename(tempURL.path, fileURL.path) != 0 {
                let message = String(cString: strerror(errno))
                throw APIKeyStorageError.localFileIOFailed(detail: "原子替換失敗：\(message)")
            }

            _ = Darwin.chmod(fileURL.path, S_IRUSR | S_IWUSR)
            var finalURL = fileURL
            var finalValues = URLResourceValues()
            finalValues.isExcludedFromBackup = true
            try? finalURL.setResourceValues(finalValues)
        } catch {
            try? fm.removeItem(at: tempURL)
            if let storageError = error as? APIKeyStorageError {
                throw storageError
            }
            throw APIKeyStorageError.localFileIOFailed(detail: error.localizedDescription)
        }
    }
}
