import Foundation
import ReadingCore
#if os(macOS)
import CoreServices
#endif

/// Silent offline dictionary fallback backed by Apple's built-in system dictionary on macOS.
/// Returns `nil` on iOS, where the UI layer can present `UIReferenceLibraryViewController` via
/// `SystemDictionarySheetPresenting` instead.
public final class SystemDictionaryService: SystemDictionaryLookingUp, Sendable {
    public init() {}

    public func lookupDefinition(for term: String) -> String? {
        #if os(macOS)
        let cleaned = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let nsTerm = cleaned as NSString
        guard let raw = DCSCopyTextDefinition(
            nil,
            cleaned as CFString,
            CFRange(location: 0, length: nsTerm.length)
        )?.takeRetainedValue() as String? else {
            return nil
        }
        return Self.cleanSystemDefinition(raw, headword: cleaned)
        #else
        return nil
        #endif
    }

    private static func cleanSystemDefinition(_ raw: String, headword: String) -> String? {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        // Collapse whitespace and trim leading headword/IPA prefix if present
        let compact = normalized
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        var body = compact
        if body.lowercased().hasPrefix(headword.lowercased() + " ") {
            body = String(body.dropFirst(headword.count)).trimmingCharacters(in: .whitespaces)
        }
        // Strip leading phonetic bars like "| ... |"
        if body.hasPrefix("|"), let closingBar = body.dropFirst().firstIndex(of: "|") {
            let after = body[body.index(after: closingBar)...].trimmingCharacters(in: .whitespaces)
            if !after.isEmpty {
                body = after
            }
        }
        guard !body.isEmpty else { return nil }
        if body.count > 220 {
            return String(body.prefix(220)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return body
    }
}
