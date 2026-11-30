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
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
        #else
        return nil
        #endif
    }
}
