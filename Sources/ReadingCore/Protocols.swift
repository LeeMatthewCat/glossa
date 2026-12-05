import Foundation

/// Thin platform adapter for translating English focus units into Traditional Chinese.
/// In Phase 1 on macOS 15+, the app layer wires Apple's offline `TranslationSession`.
public protocol SentenceTranslating: Sendable {
    func translateToTraditionalChinese(_ text: String) async throws -> String
}

/// Thin platform adapter for offline text-to-speech (words and full sentences).
public protocol SpeechSpeaking: Sendable {
    func speak(_ text: String)
    func stop()
    var isSpeaking: Bool { get }
}

/// Thin platform adapter for silent offline lookup via Apple's built-in system dictionary
/// (e.g. CoreServices `DCSCopyTextDefinition` on macOS).
public protocol SystemDictionaryLookingUp: Sendable {
    func lookupDefinition(for term: String) -> String?
}

/// Reserved extension seam for presenting Apple's native system dictionary sheet
/// on platforms without silent text extraction (e.g. `UIReferenceLibraryViewController` on iOS 16+).
public protocol SystemDictionarySheetPresenting: Sendable {
    @MainActor func presentSystemDictionary(for term: String)
}

/// Response payload returned by `WebContentFetching`.
public struct WebFetchResponse: Sendable, Equatable {
    public let data: Data
    public let finalURL: URL
    public let mimeType: String?
    public let textEncodingName: String?

    public init(
        data: Data,
        finalURL: URL,
        mimeType: String? = nil,
        textEncodingName: String? = nil
    ) {
        self.data = data
        self.finalURL = finalURL
        self.mimeType = mimeType
        self.textEncodingName = textEncodingName
    }

    public func decodedText() -> String? {
        if let encodingName = textEncodingName {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(encodingName as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
                if let text = String(data: data, encoding: String.Encoding(rawValue: nsEncoding)) {
                    return text
                }
            }
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .isoLatin1)
    }
}

/// Thin external network I/O seam for fetching public web pages, JSON endpoints, and article images.
public protocol WebContentFetching: Sendable {
    func fetch(url: URL) async throws -> WebFetchResponse
}

public extension WebContentFetching {
    func fetchData(url: URL) async throws -> Data {
        try await fetch(url: url).data
    }

    func fetchText(url: URL) async throws -> (text: String, finalURL: URL) {
        let response = try await fetch(url: url)
        guard let text = response.decodedText() else {
            throw ReadingCoreError.invalidInput("Unable to decode response text from \(url.absoluteString).")
        }
        return (text, response.finalURL)
    }
}
